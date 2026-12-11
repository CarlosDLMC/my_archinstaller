//! The running bar: Wayland objects, the event loop, the surfaces (a strip per
//! output, the open card on its full-screen surface), redraws driven by frame
//! callbacks - nothing is drawn while nothing changes.

use std::collections::HashMap;
use std::ptr::NonNull;
use std::time::Instant;

use raw_window_handle::{RawDisplayHandle, RawWindowHandle, WaylandDisplayHandle, WaylandWindowHandle};
use smithay_client_toolkit::{
    compositor::{CompositorHandler, CompositorState, SurfaceData},
    delegate_compositor, delegate_layer, delegate_output, delegate_pointer, delegate_registry, delegate_seat,
    delegate_shm,
    output::{OutputHandler, OutputState},
    reexports::calloop::{EventLoop, LoopHandle, RegistrationToken},
    reexports::calloop_wayland_source::WaylandSource,
    reexports::protocols::wp::cursor_shape::v1::client::wp_cursor_shape_device_v1::{Shape, WpCursorShapeDeviceV1},
    reexports::protocols::wp::viewporter::client::{wp_viewport::WpViewport, wp_viewporter::WpViewporter},
    registry::{ProvidesRegistryState, RegistryState},
    registry_handlers,
    seat::{
        keyboard::{KeyEvent, KeyboardData, KeyboardHandler, Keymap, Keysym, Modifiers},
        pointer::{cursor_shape::CursorShapeManager, AxisScroll, PointerEvent, PointerEventKind, PointerHandler},
        Capability, SeatHandler, SeatState,
    },
    shell::{
        wlr_layer::{Anchor, KeyboardInteractivity, Layer, LayerShell, LayerShellHandler, LayerSurface, LayerSurfaceConfigure},
        WaylandSurface,
    },
    shm::{Shm, ShmHandler},
};
use wayland_client::{
    globals::{registry_queue_init, GlobalList},
    protocol::{wl_keyboard::{self, WlKeyboard}, wl_output, wl_pointer::{self, WlPointer}, wl_seat::WlSeat, wl_surface},
    Connection, Dispatch, Proxy, QueueHandle,
};
use wayland_protocols::wp::fractional_scale::v1::client::{
    wp_fractional_scale_manager_v1::WpFractionalScaleManagerV1,
    wp_fractional_scale_v1::{self, WpFractionalScaleV1},
};

use crate::bar::{self, Action, Hit};
use crate::cards::{self, OpenCard};
use crate::gpu::{Gpu, Scene};
use crate::services::Services;
use crate::text::Fonts;
use crate::theme::Theme;

/// Linux input button codes (Qt's Left, Right and Middle buttons).
const BTN_LEFT: u32 = 0x110;
const BTN_RIGHT: u32 = 0x111;
const BTN_MIDDLE: u32 = 0x112;

/// A wgpu surface on a Wayland surface.
fn raw_surface(conn: &Connection, instance: &wgpu::Instance, wl: &wl_surface::WlSurface) -> wgpu::Surface<'static> {
    let dpy = NonNull::new(conn.backend().display_ptr() as *mut _).unwrap();
    let wl = NonNull::new(wl.id().as_ptr() as *mut _).unwrap();
    unsafe {
        instance.create_surface_unsafe(wgpu::SurfaceTargetUnsafe::RawHandle {
            raw_display_handle: RawDisplayHandle::Wayland(WaylandDisplayHandle::new(dpy)),
            raw_window_handle: RawWindowHandle::Wayland(WaylandWindowHandle::new(wl)),
        })
    }
    .expect("wgpu surface")
}

/// Its swapchain, configured: blending in gamma space like Qt - a non-sRGB
/// format and premultiplied alpha.
fn surface_config(gpu: &Gpu, surface: &wgpu::Surface<'static>, width: u32, height: u32) -> wgpu::SurfaceConfiguration {
    let caps = surface.get_capabilities(&gpu.adapter);
    let format = caps.formats.iter().copied().find(|f| !f.is_srgb()).unwrap_or(caps.formats[0]);
    let alpha_mode = if caps.alpha_modes.contains(&wgpu::CompositeAlphaMode::PreMultiplied) {
        wgpu::CompositeAlphaMode::PreMultiplied
    } else {
        caps.alpha_modes[0]
    };
    let config = wgpu::SurfaceConfiguration {
        usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
        format,
        width: width.max(1),
        height: height.max(1),
        present_mode: wgpu::PresentMode::Fifo,
        desired_maximum_frame_latency: 2,
        alpha_mode,
        view_formats: vec![],
    };
    surface.configure(&gpu.device, &config);
    config
}

/// Both, for a surface that is not one of the Wins (the audio meter's).
fn gpu_surface(conn: &Connection, instance: &wgpu::Instance, gpu: &Gpu, wl: &wl_surface::WlSurface, width: u32, height: u32) -> (wgpu::Surface<'static>, wgpu::SurfaceConfiguration) {
    let surface = raw_surface(conn, instance, wl);
    let config = surface_config(gpu, &surface, width, height);
    (surface, config)
}

/// A layer surface drawn with the GPU.
pub struct Win {
    /// First: fields drop in order, and the swapchain goes before the
    /// wl_surface it presents to (create_surface_unsafe's contract).
    gpu: Option<(wgpu::Surface<'static>, wgpu::SurfaceConfiguration)>,
    /// The output's scale it draws at (buffer_scale), with the objects that
    /// go before the surface.
    scale: Scale,
    pub layer: LayerSurface,
    /// The size its content is laid out in. With zoom 1 these are the
    /// surface's pixels; a zoomed window lays out in a screen 1 / zoom the
    /// size and draw() scales the whole scene.
    pub width: u32,
    pub height: u32,
    /// The surface's own size, in the compositor's pixels: (width, height) * zoom.
    pub real: (u32, u32),
    /// bar::density of its screen for a card or an overlay (they are smaller
    /// on a screen with big pixels), 1 for the rest. Pointer positions are
    /// divided by it on the way in, sizes and margins multiplied on the way out.
    pub zoom: f32,
    pub configured: bool,
    pub dirty: bool,
    frame_pending: bool,
    scene: Scene,
}

impl Win {
    /// `scale` is App::surface_scale of the layer's surface, asked for before
    /// its first commit.
    pub fn new(layer: LayerSurface, width: u32, height: u32, scale: Scale) -> Win {
        Win { layer, gpu: None, scale, width, height, real: (width, height), zoom: 1.0, configured: false, dirty: true, frame_pending: false, scene: Scene::new(1.0, 1.0) }
    }

    /// A window laid out at width x height and shown at `zoom` of that.
    pub fn zoomed(layer: LayerSurface, width: u32, height: u32, zoom: f32, scale: Scale) -> Win {
        Win { real: real_size(width, height, zoom), zoom, ..Win::new(layer, width, height, scale) }
    }

    /// The scale of the output it is on, which its buffer is drawn at: the
    /// compositor's preferred fractional scale, else its whole buffer scale.
    /// 1 on a screen that is not scaled.
    pub fn buffer_scale(&self) -> f32 {
        let wl = self.layer.wl_surface();
        match self.scale.fractional {
            Some(_) => self.scale.preferred as f32 / 120.0,
            // wl_surface.set_buffer_scale is version 3.
            None if wl.version() >= 3 => wl.data::<SurfaceData>().map_or(1, |d| d.scale_factor()).max(1) as f32,
            None => 1.0,
        }
    }

    /// The buffer: the surface's size at buffer_scale, rounded half away
    /// from zero (as wp_fractional_scale_v1 asks).
    fn buffer_size(&self) -> (u32, u32) {
        let k = self.buffer_scale();
        if k == 1.0 {
            return self.real;
        }
        let px = |v: u32| ((v as f32 * k).round() as u32).max(1);
        (px(self.real.0), px(self.real.1))
    }

    /// A new layout size, and a new place (top, left margins) with it: the
    /// surface is asked for both at the window's zoom. The caller commits.
    pub fn resize(&mut self, width: u32, height: u32, at: Option<(i32, i32)>) {
        (self.width, self.height) = (width, height);
        self.real = real_size(width, height, self.zoom);
        self.layer.set_size(self.real.0, self.real.1);
        if let Some((top, left)) = at {
            let z = |v: i32| (v as f32 * self.zoom).round() as i32;
            self.layer.set_margin(z(top), 0, 0, z(left));
        }
    }
}

/// A layout size as surface pixels at `zoom`.
pub fn real_size(width: u32, height: u32, zoom: f32) -> (u32, u32) {
    if zoom == 1.0 {
        (width, height)
    } else {
        ((width as f32 * zoom).ceil() as u32, (height as f32 * zoom).ceil() as u32)
    }
}

/// A window on a scaled output (DisplayDensity.sh gives a screen with small
/// pixels 1.25 to 2) draws at that scale: its buffer is the surface's size
/// times the scale, shown at the surface's size, so text, pictures and edges
/// land on the screen's own pixels instead of being stretched by the
/// compositor. The fractional scale (wp_fractional_scale_v1) through a
/// wp_viewport; without it the whole wl_surface.preferred_buffer_scale and
/// set_buffer_scale. The surface's size, the layout and the pointer stay in
/// the compositor's (logical) pixels.
pub struct Scale {
    fractional: Option<WpFractionalScaleV1>,
    /// Made at the first frame drawn at a scale other than 1.
    viewport: Option<WpViewport>,
    /// The fractional scale, in 120ths (the protocol's unit).
    preferred: u32,
    /// What the surface was last given: the viewport's destination, the
    /// buffer scale.
    destination: (i32, i32),
    buffer_scale: i32,
}

impl Scale {
    /// Before a frame is presented (its commit takes these): the viewport
    /// shows the buffer at the surface's size, or the buffer scale says what
    /// the buffer is. Nothing on a screen that is not scaled.
    fn apply(&mut self, surface: &wl_surface::WlSurface, viewporter: Option<&WpViewporter>, qh: &QueueHandle<App>, size: (u32, u32), k: f32) {
        if self.fractional.is_some() {
            if self.viewport.is_none() && k != 1.0 {
                self.viewport = viewporter.map(|v| v.get_viewport(surface, qh, ()));
            }
            let dest = (size.0.max(1) as i32, size.1.max(1) as i32);
            if let Some(v) = self.viewport.as_ref().filter(|_| self.destination != dest) {
                v.set_destination(dest.0, dest.1);
                self.destination = dest;
            }
        } else if k as i32 != self.buffer_scale {
            self.buffer_scale = k as i32;
            surface.set_buffer_scale(self.buffer_scale);
        }
    }
}

impl Drop for Scale {
    fn drop(&mut self) {
        if let Some(f) = self.fractional.take() {
            f.destroy();
        }
        if let Some(v) = self.viewport.take() {
            v.destroy();
        }
    }
}

pub struct Strip {
    pub output: wl_output::WlOutput,
    pub name: String,
    pub win: Win,
    pub screen_width: f32,
    pub screen_height: f32,
    /// bar::density: the strip is smaller on a screen with big pixels.
    pub density: f32,
    pub hits: Vec<Hit>,
    pub pointer: Option<(f32, f32)>,
    /// Which plain Texts have changed (see TextMemo).
    pub texts: crate::text::TextMemo,
}

impl Strip {
    /// The screen as this output's cards and overlays lay out in it: its
    /// size / density (Win::zoom) - a 27" 1920x1080 is a 2400x1350 one to them.
    pub fn layout_screen(&self) -> (f32, f32) {
        ((self.screen_width / self.density).round(), (self.screen_height / self.density).round())
    }
}

/// The modifiers held (Qt's event.modifiers).
#[derive(Clone, Copy, Default, Debug)]
pub struct Mods {
    pub shift: bool,
    pub ctrl: bool,
    pub alt: bool,
}

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum WinRef {
    Strip(usize),
    Card,
    Osd(crate::osd::OsdKind),
    Crt(usize),
    Reveal(usize),
}

/// Output of a finished helper process.
pub struct ProcDone {
    pub stdout: String,
    pub ok: bool,
}

pub struct App {
    pub conn: Connection,
    pub qh: QueueHandle<App>,
    pub handle: LoopHandle<'static, App>,
    pub(crate) registry: RegistryState,
    outputs: OutputState,
    seats: SeatState,
    pub compositor: CompositorState,
    pub layer_shell: LayerShell,
    pub shm: Shm,
    pub viewporter: Option<WpViewporter>,
    /// The output scales (Scale).
    fractional: Option<WpFractionalScaleManagerV1>,
    pub subcompositor: Option<smithay_client_toolkit::subcompositor::SubcompositorState>,
    /// The overview's window capture (shots.rs).
    pub shots: crate::shots::Shots,
    cursor_shapes: Option<CursorShapeManager>,
    pointer: Option<(WlPointer, Option<WpCursorShapeDeviceV1>)>,
    keyboard: Option<WlKeyboard>,
    enter_serial: u32,
    /// The surface holding the keyboard, and Shift.
    kbd_focus: Option<WinRef>,
    shift: bool,
    mods: Mods,
    /// Ctrl shortcuts on a non-Latin layout (App::key).
    latin: LatinKeys,
    /// Qt's event.isAutoRepeat: true while a held key's repeat is dispatched.
    pub key_repeat: bool,
    /// The cursor shape sent since the pointer last entered a surface.
    cursor: Option<Shape>,
    /// The widget a button went down on: a click is a release on the same one.
    pressed: Option<(WinRef, u32, Action)>,
    /// A finger's scroll begun (QtWayland's mScrollBeginSent), with the
    /// rounding error its pixel deltas carry (mScrollDeltaRemainder).
    finger: Option<(f64, f64)>,
    pub instance: wgpu::Instance,
    pub gpu: Option<Gpu>,
    pub fonts: Fonts,
    pub theme: Theme,
    pub strips: Vec<Strip>,
    pub card: Option<OpenCard>,
    pub osds: Vec<crate::osd::Osd>,
    /// `rust-bar crt`: the CRT power-off windows instead of strips.
    pub crt_mode: bool,
    pub crts: Vec<crate::crt::CrtWin>,
    /// The wallpaper reveal, one window per screen while it runs.
    pub reveals: Vec<crate::wallpaper::RevealWin>,
    pub svc: Services,
    pub(crate) running: HashMap<String, (Instant, u32)>,
    pub(crate) timers: HashMap<&'static str, RegistrationToken>,
    pub exit: bool,
    /// When the bar started: the wallust palette load lands just after it.
    pub(crate) started: Instant,
    /// Results of work done off the main thread, run back on the event loop.
    pub(crate) bg_tx: smithay_client_toolkit::reexports::calloop::channel::Sender<Box<dyn FnOnce(&mut App) + Send>>,
    /// The one decode thread's queue (runtime.rs, background()).
    pub(crate) bg_jobs: std::sync::mpsc::Sender<Box<dyn FnOnce() + Send>>,
}

impl App {
    pub fn run(crt_mode: bool) {
        if !crt_mode {
            crate::ipc::single_instance();
        }
        // Started outside a Wayland session (a TTY, ssh): a message and exit
        // status 1, not an abort and a core dump.
        let Ok(conn) = Connection::connect_to_env() else {
            eprintln!("rust-bar: no Wayland display (WAYLAND_DISPLAY)");
            std::process::exit(1);
        };
        let (globals, queue) = registry_queue_init::<App>(&conn).expect("registry");
        let qh = queue.handle();
        let mut ev: EventLoop<'static, App> = EventLoop::try_new().expect("event loop");
        WaylandSource::new(conn.clone(), queue).insert(ev.handle()).expect("wayland source");
        let (bg_tx, bg_rx) = smithay_client_toolkit::reexports::calloop::channel::channel::<Box<dyn FnOnce(&mut App) + Send>>();
        ev.handle()
            .insert_source(bg_rx, |e, _, app: &mut App| {
                if let smithay_client_toolkit::reexports::calloop::channel::Event::Msg(f) = e {
                    f(app);
                }
            })
            .expect("background channel");

        let mut theme = Theme::fallback();
        if let Ok(t) = std::fs::read_to_string(crate::services::palette_path()) {
            theme.apply_json(&t);
        }
        let viewporter = bind_viewporter(&globals, &qh);
        let compositor = CompositorState::bind(&globals, &qh).expect("wl_compositor");
        let subcompositor = smithay_client_toolkit::subcompositor::SubcompositorState::bind(compositor.wl_compositor().clone(), &globals, &qh).ok();
        let mut app = App {
            conn: conn.clone(),
            qh: qh.clone(),
            handle: ev.handle(),
            bg_tx,
            bg_jobs: crate::runtime::decode_thread(),
            registry: RegistryState::new(&globals),
            outputs: OutputState::new(&globals, &qh),
            seats: SeatState::new(&globals, &qh),
            compositor,
            subcompositor,
            shots: crate::shots::Shots::bind(&globals, &qh),
            layer_shell: LayerShell::bind(&globals, &qh).expect("wlr-layer-shell"),
            shm: Shm::bind(&globals, &qh).expect("wl_shm"),
            viewporter,
            fractional: globals.bind::<WpFractionalScaleManagerV1, _, _>(&qh, 1..=1, ()).ok(),
            cursor_shapes: CursorShapeManager::bind(&globals, &qh).ok(),
            pointer: None,
            keyboard: None,
            enter_serial: 0,
            cursor: None,
            pressed: None,
            finger: None,
            instance: Gpu::new_instance(),
            gpu: None,
            fonts: Fonts::new(),
            theme,
            strips: Vec::new(),
            card: None,
            osds: Vec::new(),
            crt_mode,
            crts: Vec::new(),
            reveals: Vec::new(),
            kbd_focus: None,
            shift: false,
            mods: Mods::default(),
            latin: LatinKeys::default(),
            key_repeat: false,
            svc: Services::default(),
            running: HashMap::new(),
            timers: HashMap::new(),
            exit: false,
            started: Instant::now(),
        };
        if crt_mode {
            crate::crt::start(&mut app);
        } else {
            crate::services::start(&mut app);
            crate::ipc::listen(&mut app);
        }
        while !app.exit {
            // The compositor went away (a logout, mango quitting): leave
            // quietly, as Qt does - an expect here aborted with a core dump.
            // Nothing is torn down: every surface died with the connection.
            // Any other error (mango cut the bar off for a protocol error and
            // runs on) is a crash: status 1, which StartBar.sh starts the bar
            // again for - and the polkit agent with it.
            let res = ev.dispatch(None, &mut app);
            // A protocol error that was read in does not fail the dispatch
            // (the event queue drops it, calloop's Wayland source passes on
            // I/O errors only): the loop went on polling the closed socket,
            // a core at full load.
            if let Some(p) = conn.protocol_error() {
                eprintln!("rust-bar: {p}");
                std::process::exit(1);
            }
            if let Err(e) = res {
                let Some(why) = loop_error(&conn, &e) else { std::process::exit(0) };
                eprintln!("rust-bar: {why}");
                std::process::exit(1);
            }
            app.redraw_dirty();
        }
    }

    /// Every strip and the open card: what all of them show changed (the
    /// palette). A redraw of the card re-renders its full-screen surface and
    /// makes mango recomposite and re-blur the screen: data goes only to the
    /// windows that show it (mark_strips_dirty, mark_card_dirty).
    pub fn mark_all_dirty(&mut self) {
        self.mark_strips_dirty();
        if let Some(c) = &mut self.card {
            c.win.dirty = true;
        }
    }

    /// The strips, for what they show (bar.rs: mango's tags and title, the
    /// layout, the stats, the clock, the bell, the weather pill, the volume,
    /// the battery, the Wi-Fi and VPN icons and which widgets there are). A
    /// card is a window of its own, repainted only for what it shows.
    pub fn mark_strips_dirty(&mut self) {
        for s in &mut self.strips {
            s.win.dirty = true;
        }
    }

    /// The open card, when it is one of `kinds`: the cards that show what
    /// changed.
    pub fn mark_card_dirty(&mut self, kinds: &[cards::CardKind]) {
        if let Some(c) = self.card.as_mut().filter(|c| kinds.contains(&c.kind)) {
            c.win.dirty = true;
        }
    }

    fn create_strip(&mut self, output: wl_output::WlOutput) {
        let info = self.outputs.info(&output);
        let name = info.as_ref().and_then(|i| i.name.clone()).unwrap_or_default();
        let current = info.as_ref().and_then(|i| i.modes.iter().find(|m| m.current).map(|m| m.dimensions));
        let logical = info.as_ref().and_then(|i| i.logical_size);
        let (sw, sh) = logical.or(current).map(|(w, h)| (w as f32, h as f32)).unwrap_or((2560.0, 1440.0));
        let surface = self.compositor.create_surface(&self.qh);
        let layer = self.layer_shell.create_layer_surface(&self.qh, surface, Layer::Top, Some("rust-bar:bar"), Some(&output));
        let scale = self.surface_scale(layer.wl_surface());
        let density = bar::density((sw, sh), info.as_ref().map_or((0, 0), |i| i.physical_size));
        let height = bar::strip_height(sw, density);
        layer.set_anchor(Anchor::TOP | Anchor::LEFT | Anchor::RIGHT);
        layer.set_size(0, height);
        layer.set_exclusive_zone(bar::exclusive_zone(height, self.svc.mango.game_mode));
        layer.set_keyboard_interactivity(KeyboardInteractivity::None);
        layer.commit();
        self.strips.push(Strip {
            output,
            name,
            win: Win::new(layer, 0, height, scale),
            screen_width: sw,
            screen_height: sh,
            density,
            hits: Vec::new(),
            pointer: None,
            texts: Default::default(),
        });
    }

    /// Game mode changes the gap the strip leaves for windows.
    pub fn update_exclusive_zones(&mut self) {
        for s in &self.strips {
            s.win.layer.set_exclusive_zone(bar::exclusive_zone(s.win.height, self.svc.mango.game_mode));
            s.win.layer.commit();
        }
    }

    pub fn output_name(&self, o: &wl_output::WlOutput) -> Option<String> {
        self.outputs.info(o).and_then(|i| i.name)
    }

    /// The Scale of a new layer surface, made before its first commit: the
    /// compositor sends the output's scale ahead of the first configure, so
    /// the first frame is drawn at it.
    pub fn surface_scale(&self, surface: &wl_surface::WlSurface) -> Scale {
        let fractional = match (&self.fractional, &self.viewporter) {
            (Some(m), Some(_)) => Some(m.get_fractional_scale(surface, &self.qh, surface.clone())),
            _ => None,
        };
        Scale { fractional, viewport: None, preferred: 120, destination: (0, 0), buffer_scale: 1 }
    }

    /// An output's scale, as its strip draws at it (Win::buffer_scale): what
    /// a picture for a window on it is decoded at. 1 without a strip there.
    pub fn output_scale(&self, output: &wl_output::WlOutput) -> f32 {
        self.strips.iter().find(|s| &s.output == output).map_or(1.0, |s| s.win.buffer_scale())
    }

    pub fn win_mut(&mut self, w: WinRef) -> Option<&mut Win> {
        match w {
            WinRef::Strip(i) => self.strips.get_mut(i).map(|s| &mut s.win),
            WinRef::Card => self.card.as_mut().map(|c| &mut c.win),
            WinRef::Osd(k) => self.osd_mut(k).map(|o| &mut o.win),
            WinRef::Crt(i) => self.crts.get_mut(i).map(|c| &mut c.win),
            WinRef::Reveal(i) => self.reveals.get_mut(i).map(|r| &mut r.win),
        }
    }

    fn win_of(&self, surface: &wl_surface::WlSurface) -> Option<WinRef> {
        if let Some(i) = self.strips.iter().position(|s| s.win.layer.wl_surface() == surface) {
            return Some(WinRef::Strip(i));
        }
        if self.card.as_ref().map_or(false, |c| c.win.layer.wl_surface() == surface) {
            return Some(WinRef::Card);
        }
        if let Some(o) = self.osds.iter().find(|o| o.win.layer.wl_surface() == surface) {
            return Some(WinRef::Osd(o.kind));
        }
        if let Some(i) = self.crts.iter().position(|c| c.win.layer.wl_surface() == surface) {
            return Some(WinRef::Crt(i));
        }
        if let Some(i) = self.reveals.iter().position(|r| r.win.layer.wl_surface() == surface) {
            return Some(WinRef::Reveal(i));
        }
        None
    }

    fn ensure_gpu(&mut self, w: WinRef) {
        let conn = self.conn.clone();
        let instance = self.instance.clone();
        let need_gpu = self.gpu.is_none();
        let Some(win) = self.win_mut(w) else { return };
        if win.gpu.is_some() {
            return;
        }
        let surface = raw_surface(&conn, &instance, win.layer.wl_surface());
        if need_gpu {
            self.gpu = Some(Gpu::new(Some(&surface), instance));
        }
        let win = self.win_mut(w).unwrap();
        let (width, height) = win.buffer_size();
        let config = surface_config(self.gpu.as_ref().unwrap(), &surface, width, height);
        self.win_mut(w).unwrap().gpu = Some((surface, config));
    }

    pub fn redraw_dirty(&mut self) {
        // The Wi-Fi icon blinks while a connection attempt runs, and the
        // networks card shows ПОДКЛЮЧЕНИЕ.
        let connecting = crate::wifi_card::connecting(self);
        if connecting != self.svc.wifi_connecting {
            self.svc.wifi_connecting = connecting;
            self.svc.wifi.pulse.set_running(connecting, Instant::now(), 450);
            self.mark_strips_dirty();
            self.mark_card_dirty(&[cards::CardKind::Wifi]);
        }
        if self.card.as_ref().and_then(|c| c.meter_win.as_ref()).map_or(false, |m| m.dirty && !m.frame_pending && m.gpu.is_some()) {
            self.draw_meter();
        }
        if self.card.as_ref().map_or(false, |c| c.win.dirty) {
            self.svc.pult_scanning = crate::pult::scanning(self);
            self.svc.vpn_busy = (crate::vpn::time_busy(self), crate::vpn::weather_busy(self));
            self.svc.agent_busy = self.is_running("agent-usage");
            cards::update_height(self);
        }
        for i in 0..self.strips.len() {
            let w = &self.strips[i].win;
            if w.configured && w.dirty && !w.frame_pending {
                self.draw(WinRef::Strip(i));
            }
        }
        if let Some(c) = &self.card {
            if c.win.configured && c.win.dirty && !c.win.frame_pending {
                self.draw(WinRef::Card);
            }
        }
        let kinds: Vec<_> = self.osds.iter().filter(|o| o.win.configured && o.win.dirty && !o.win.frame_pending).map(|o| o.kind).collect();
        for k in kinds {
            self.draw(WinRef::Osd(k));
        }
        for i in 0..self.crts.len() {
            let w = &self.crts[i].win;
            if w.configured && w.dirty && !w.frame_pending {
                self.draw(WinRef::Crt(i));
            }
        }
        for i in 0..self.reveals.len() {
            let w = &self.reveals[i].win;
            if w.configured && w.dirty && !w.frame_pending {
                self.draw(WinRef::Reveal(i));
            }
        }
    }

    fn draw(&mut self, w: WinRef) {
        self.ensure_gpu(w);
        let viewporter = self.viewporter.clone();
        let Some(win) = self.win_mut(w) else { return };
        let (width, height) = (win.width, win.height);
        let (real, zoom) = (win.real, win.zoom);
        // On a scaled output the buffer is the surface at the output's scale
        // (Scale), and the whole window is drawn through it, its rectangles
        // on whole screen pixels as a zoomed window's.
        let (k, size) = (win.buffer_scale(), win.buffer_size());
        let mut scene = std::mem::replace(&mut win.scene, Scene::new(1.0, 1.0));
        scene.clear(size.0 as f32, size.1 as f32);
        if k != 1.0 {
            scene.scale(k, k);
            scene.snap = k;
            scene.output_scale = k;
        }
        if zoom != 1.0 {
            // The whole window through the zoom, its rectangles on whole
            // pixels (Scene::snap): a 1 px line is 0.8 px wide otherwise.
            scene.scale(zoom, zoom);
            scene.snap = zoom * k;
        }
        let animating = match w {
            WinRef::Strip(i) => {
                let mut memo = std::mem::take(&mut self.strips[i].texts);
                let s = &self.strips[i];
                let ctx = bar::Ctx {
                    width: width as f32,
                    screen_width: s.screen_width,
                    density: s.density,
                    name: &s.name,
                    pointer: s.pointer,
                    open: self.card.as_ref().filter(|c| c.strip == i).map(|c| c.kind),
                    wifi_pulse: self.svc.wifi_card.strip == Some(i),
                };
                // The wallust palette loads just after the first frame, and to
                // Qt that is a change: every strip text whose colour it moved
                // is gray from then on (TextMemo). A silent pass in the
                // built-in colours gives this bar that history.
                if memo.is_empty() && self.started.elapsed() < std::time::Duration::from_secs(5) {
                    let mut dry = Scene::new(1.0, 1.0);
                    dry.clear(width as f32, height as f32);
                    let _ = bar::draw(&mut dry, &mut self.fonts, &Theme::fallback(), &self.svc, &ctx, &mut memo);
                }
                let (hits, animating) = bar::draw(&mut scene, &mut self.fonts, &self.theme, &self.svc, &ctx, &mut memo);
                self.strips[i].hits = hits;
                self.strips[i].texts = memo;
                // The open card hangs from an icon of this strip: it follows it.
                if self.card.as_ref().map_or(false, |c| c.strip == i) {
                    cards::follow_strip(self);
                }
                animating
            }
            WinRef::Card => {
                let gpu = self.gpu.as_mut().unwrap();
                let card = self.card.as_mut().unwrap();
                cards::draw(card, &mut scene, &mut self.fonts, gpu, &self.theme, &self.svc)
            }
            WinRef::Osd(k) => {
                let o = self.osds.iter_mut().find(|o| o.kind == k).unwrap();
                crate::osd::draw(o, &mut scene, &mut self.fonts, &self.theme, &self.svc)
            }
            WinRef::Crt(i) => {
                let gpu = self.gpu.as_mut().unwrap();
                crate::crt::draw(&mut self.crts[i], &mut scene, gpu)
            }
            WinRef::Reveal(i) => {
                let gpu = self.gpu.as_mut().unwrap();
                crate::wallpaper::draw_reveal(&mut self.reveals[i], &mut scene, gpu, &self.svc, &self.theme)
            }
        };
        let qh = self.qh.clone();
        let device = self.gpu.as_ref().unwrap().device.clone();
        let win = self.win_mut(w).unwrap();
        let (surface, config) = win.gpu.as_mut().unwrap();
        let (width, height) = size;
        if config.width != width.max(1) || config.height != height.max(1) {
            config.width = width.max(1);
            config.height = height.max(1);
            surface.configure(&device, config);
        }
        let format = config.format;
        let frame = match surface.get_current_texture() {
            Ok(f) => f,
            Err(_) => {
                surface.configure(&device, config);
                win.scene = scene;
                return;
            }
        };
        let view = frame.texture.create_view(&Default::default());
        let wl = win.layer.wl_surface().clone();
        wl.frame(&qh, wl.clone());
        win.scale.apply(&wl, viewporter.as_ref(), &qh, real, k);
        let gpu = self.gpu.as_mut().unwrap();
        gpu.render(&mut self.fonts, &mut scene, &view, format, (width, height), [0.0, 0.0, 0.0, 0.0]);
        frame.present();
        let win = self.win_mut(w).unwrap();
        win.scene = scene;
        // Still animating: the next frame callback draws again.
        win.dirty = animating;
        win.frame_pending = true;
        if w == WinRef::Card {
            self.place_meter();
        }
    }

    /// The audio card's meter onto its own surface once the card has placed it.
    fn place_meter(&mut self) {
        // Its clock runs while the meter has a node.
        if self.card.as_ref().map_or(false, |c| c.kind == cards::CardKind::Audio && c.meter_node) {
            crate::audio_card::start_meter(self);
        }
        let Some(card) = self.card.as_mut() else { return };
        if card.kind != cards::CardKind::Audio {
            return;
        }
        // On a zoomed card the card draws the meter itself: a surface of its
        // own would have to sit on the very pixels the zoomed hole snaps to.
        if card.meter_win.is_none() && card.meter_at.is_some() && card.win.zoom == 1.0 {
            let parent = card.win.layer.wl_surface().clone();
            let m = crate::audio_card::MeterWin::new(self, &parent);
            self.card.as_mut().unwrap().meter_win = m;
        }
        let card = self.card.as_mut().unwrap();
        // The meter is drawn at the scale of the card's frame just drawn
        // (a scaled output's), so it fills the hole that frame cut.
        let (at, k) = (card.meter_at, card.win.buffer_scale());
        let Some(m) = card.meter_win.as_mut() else { return };
        if m.place(at, k) {
            card.win.dirty = true;
        }
        // A new palette (the card redraws for it) or the node going: this
        // surface paints the plate and segments too. Otherwise a card frame
        // leaves it alone; meter_tick asks for a frame when the level moves.
        if m.look != Some(crate::audio_card::meter_look(&self.theme, card.meter_node)) {
            m.dirty = true;
        }
        if m.dirty && !m.frame_pending {
            self.draw_meter();
        }
    }

    /// One frame of the meter's own surface.
    fn draw_meter(&mut self) {
        let (conn, instance) = (self.conn.clone(), self.instance.clone());
        // A scaled buffer is shown the card's way (Scale): through a
        // viewport where the card has a fractional scale.
        let viewporter = self.viewporter.clone().filter(|_| self.card.as_ref().is_some_and(|c| c.win.scale.fractional.is_some()));
        let Some(gpu) = self.gpu.as_mut() else { return };
        let Some(card) = self.card.as_mut() else { return };
        let (level, hold) = if card.meter_node { (card.meter.0, card.meter.1) } else { (0.0, 0.0) };
        let Some(m) = card.meter_win.as_mut() else { return };
        let k = m.scale;
        let (w, h) = m.buffer_size();
        if m.gpu.is_none() {
            m.gpu = Some(gpu_surface(&conn, &instance, gpu, &m.surface, w, h));
        }
        let (surface, config) = m.gpu.as_mut().unwrap();
        if (config.width, config.height) != (w, h) {
            (config.width, config.height) = (w, h);
            surface.configure(&gpu.device, config);
        }
        let Ok(frame) = surface.get_current_texture() else {
            surface.configure(&gpu.device, config);
            return;
        };
        let format = config.format;
        let mut scene = Scene::new(1.0, 1.0);
        scene.clear(w as f32, h as f32);
        if m.live && k == 1.0 {
            // What the card's hole leaves out: its plate, then the segments.
            scene.fill(0.0, 0.0, w as f32, h as f32, self.theme.col_plate);
            crate::audio_card::meter_cells(&mut scene, &self.theme, m.frac.0, m.frac.1, m.width, level, hold);
        } else if m.live {
            // At another scale, in the card's own screen pixels: drawn where
            // the card draws them, rounded as it rounds them (and its hole),
            // then moved onto this buffer, which starts at the screen pixel
            // under the surface's corner - so the clip reaches to its far one.
            let (x, y) = (m.pos().0 as f32, m.pos().1 as f32);
            let (dx, dy) = ((k * x).round(), (k * y).round());
            scene.clear(dx + w as f32, dy + h as f32);
            scene.scale(k, k);
            scene.translate(x, y);
            scene.snap = k;
            scene.output_scale = k;
            scene.fill(0.0, 0.0, m.size.0 as f32, m.size.1 as f32, self.theme.col_plate);
            crate::audio_card::meter_cells(&mut scene, &self.theme, m.frac.0, m.frac.1, m.width, level, hold);
            scene.shift(-dx, -dy);
        }
        let view = frame.texture.create_view(&Default::default());
        m.surface.frame(&self.qh, m.surface.clone());
        m.apply_scale(viewporter.as_ref(), &self.qh);
        gpu.render(&mut self.fonts, &mut scene, &view, format, (w, h), [0.0, 0.0, 0.0, 0.0]);
        frame.present();
        m.look = Some(crate::audio_card::meter_look(&self.theme, card.meter_node));
        m.dirty = false;
        m.frame_pending = true;
    }

    fn set_cursor(&mut self, shape: Shape) {
        if self.cursor == Some(shape) {
            return;
        }
        self.cursor = Some(shape);
        if let Some((_, Some(dev))) = &self.pointer {
            dev.set_shape(self.enter_serial, shape);
        }
    }

    /// The cursor over a hit: the hand of the MouseAreas' cursorShape over a
    /// control, else the arrow - over the text fields too: Qt 6.12's
    /// QQuickTextInput sets no cursor (only TextEdit takes the I-beam), and
    /// no item under the bar's fields sets one.
    fn cursor_at(&self, w: WinRef, hit: Option<Action>) -> Shape {
        match hit {
            // The Wi-Fi password TextInput is a control of the card's chain.
            Some(Action::Card(crate::wifi_card::INPUT)) if w == WinRef::Card && self.card.as_ref().map_or(false, |c| c.kind == cards::CardKind::Wifi) => Shape::Default,
            Some(Action::Hover(_)) | None => Shape::Default,
            Some(_) => Shape::Pointer,
        }
    }

    fn hit_at(&self, w: WinRef, x: f32, y: f32) -> Option<Action> {
        let hits = match w {
            WinRef::Strip(i) => &self.strips[i].hits,
            WinRef::Card => &self.card.as_ref()?.hits,
            WinRef::Osd(k) => {
                let o = self.osd(k)?;
                if let Some(a) = o.st.shape_at(x, y) {
                    return Some(a);
                }
                &o.hits
            }
            WinRef::Crt(_) | WinRef::Reveal(_) => return None,
        };
        hits.iter().rev().find(|h| h.contains(x, y)).map(|h| h.action)
    }

    fn set_pointer(&mut self, w: WinRef, p: Option<(f32, f32)>) {
        match w {
            WinRef::Strip(i) => self.strips[i].pointer = p,
            WinRef::Card => {
                if let Some(c) = &mut self.card {
                    c.pointer = p;
                }
            }
            WinRef::Osd(k) => {
                if let Some(o) = self.osd_mut(k) {
                    o.st.pointer = p;
                }
            }
            WinRef::Crt(_) | WinRef::Reveal(_) => {}
        }
    }

    fn pointer_of(&self, w: WinRef) -> Option<(f32, f32)> {
        match w {
            WinRef::Strip(i) => self.strips[i].pointer,
            WinRef::Card => self.card.as_ref()?.pointer,
            WinRef::Osd(k) => self.osd(k)?.st.pointer,
            WinRef::Crt(_) | WinRef::Reveal(_) => None,
        }
    }

    /// A key press, or a repeat of a held one (key_repeat): Keys.onPressed of
    /// the overlay holding the keyboard, else of the open card.
    fn key(&mut self, mut event: KeyEvent) {
        // QXkbCommon::keysymToQtKey: with Ctrl held, a key whose keysym is not
        // Latin-1 is the Latin key it is in another layout - Ctrl+К on the ru
        // layout is Ctrl+R (the carousel's random card), Ctrl+Ф Ctrl+A. The
        // text stays as typed.
        if self.mods.ctrl && !is_latin1(event.keysym.raw()) {
            if let Some(sym) = self.latin.lookup(event.raw_code + 8) {
                event.keysym = Keysym::new(sym);
            }
        }
        if let Some(WinRef::Osd(k)) = self.kbd_focus {
            if self.osd(k).is_some() {
                // Qt's nativeScanCode is the XKB keycode: evdev + 8.
                crate::osd::key(self, k, event.keysym, event.raw_code + 8, self.mods, event.utf8.as_deref());
                return;
            }
        }
        if self.card.is_some() {
            cards::key(self, event.keysym, self.mods, event.utf8.as_deref());
        }
    }

    /// A finger's scroll frame over a card or the clipboard list, made into
    /// QWheelEvents as QtWayland does (flushScrollEvent): a frame whose
    /// angleDelta is not null is a ScrollUpdate - a ScrollBegin first, for
    /// the first one - whose pixelDelta is the frame's value rounded, the
    /// error carried to the next frame (pixelDeltaAndError); axis_stop ends
    /// it (ScrollEnd).
    fn finger_scroll(&mut self, w: WinRef, h: &AxisScroll, v: &AxisScroll, angle: (f32, f32), time: u32) {
        use crate::cards::Scroll;
        let send = |app: &mut App, s: Scroll| match w {
            WinRef::Card => cards::finger_scroll(app, s),
            WinRef::Osd(crate::osd::OsdKind::Wallpaper) => crate::wallpaper::finger_scroll(app, s),
            _ => crate::clip::finger_scroll(app, s),
        };
        if angle != (0.0, 0.0) {
            if self.finger.is_none() {
                self.finger = Some((0.0, 0.0));
                send(self, Scroll::Begin { time });
            }
            let Some(rest) = self.finger.as_mut() else { return };
            // qRound of the value and the error so far, as QPointF::toPoint.
            let (px, py) = ((h.absolute + rest.0 + 0.5).floor(), (v.absolute + rest.1 + 0.5).floor());
            *rest = (rest.0 + h.absolute - px, rest.1 + v.absolute - py);
            send(self, Scroll::Update { dx: px as f32, dy: py as f32, angle, time });
        }
        if h.stop || v.stop {
            self.end_finger_scroll();
        }
    }

    /// ScrollEnd, wherever the pointer is by then (QtWayland sends it to the
    /// scroll's target): the Flickables that took the scroll come to rest.
    fn end_finger_scroll(&mut self) {
        if self.finger.take().is_some() {
            cards::finger_scroll(self, crate::cards::Scroll::End);
            crate::clip::finger_scroll(self, crate::cards::Scroll::End);
            crate::wallpaper::finger_scroll(self, crate::cards::Scroll::End);
        }
    }
}

fn bind_viewporter(globals: &GlobalList, qh: &QueueHandle<App>) -> Option<WpViewporter> {
    globals.bind::<WpViewporter, _, _>(qh, 1..=1, ()).ok()
}

/// What stopped the event loop - None for the compositor going away, the
/// connection closed or reset under the bar. mango closes it after sending a
/// protocol error too, and a flush that runs into the closed socket first
/// reports only that (EPIPE, which the backend then keeps): what is left to
/// read is read, so an error sent before the close is seen.
fn loop_error(conn: &Connection, e: &smithay_client_toolkit::reexports::calloop::Error) -> Option<String> {
    use std::io::ErrorKind::{BrokenPipe, ConnectionAborted, ConnectionReset, NotConnected, UnexpectedEof};
    // calloop wraps an event source's error in its own.
    let mut io = None;
    let mut err: Option<&(dyn std::error::Error + 'static)> = Some(e);
    while let Some(x) = err {
        if let Some(i) = x.downcast_ref::<std::io::Error>() {
            io = Some(i);
            break;
        }
        err = std::error::Error::source(x);
    }
    let closed = io.is_some_and(|i| matches!(i.kind(), BrokenPipe | ConnectionReset | ConnectionAborted | NotConnected | UnexpectedEof));
    if closed && conn.protocol_error().is_none() {
        if let Some(guard) = conn.prepare_read() {
            let _ = guard.read();
        }
    }
    match (conn.protocol_error(), io) {
        (Some(p), _) => Some(p.to_string()),
        (None, _) if closed => None,
        (None, Some(i)) => Some(i.to_string()),
        (None, None) => Some(e.to_string()),
    }
}

impl Dispatch<WpViewporter, ()> for App {
    fn event(_: &mut App, _: &WpViewporter, _: <WpViewporter as Proxy>::Event, _: &(), _: &Connection, _: &QueueHandle<App>) {}
}

impl Dispatch<WpViewport, ()> for App {
    fn event(_: &mut App, _: &WpViewport, _: <WpViewport as Proxy>::Event, _: &(), _: &Connection, _: &QueueHandle<App>) {}
}

impl Dispatch<WpFractionalScaleManagerV1, ()> for App {
    fn event(_: &mut App, _: &WpFractionalScaleManagerV1, _: <WpFractionalScaleManagerV1 as Proxy>::Event, _: &(), _: &Connection, _: &QueueHandle<App>) {}
}

/// A window's output scale (Scale): it is drawn again at the new one.
impl Dispatch<WpFractionalScaleV1, wl_surface::WlSurface> for App {
    fn event(app: &mut App, _: &WpFractionalScaleV1, event: wp_fractional_scale_v1::Event, surface: &wl_surface::WlSurface, _: &Connection, _: &QueueHandle<App>) {
        let wp_fractional_scale_v1::Event::PreferredScale { scale } = event else { return };
        // 0 (a monitor scale under 1/240: mango takes down to 0.001) is no
        // scale: the window keeps the one it has. At 0 its buffer, the
        // card's outline picture and the text would have no size.
        if scale == 0 {
            return;
        }
        let Some(w) = app.win_of(surface) else { return };
        if let Some(win) = app.win_mut(w).filter(|win| win.scale.preferred != scale) {
            win.scale.preferred = scale;
            win.dirty = true;
        }
    }
}

impl CompositorHandler for App {
    /// The whole buffer scale changed: a window that has no fractional one
    /// draws at it (Win::buffer_scale).
    fn scale_factor_changed(&mut self, _: &Connection, _: &QueueHandle<Self>, surface: &wl_surface::WlSurface, _: i32) {
        let Some(w) = self.win_of(surface) else { return };
        if let Some(win) = self.win_mut(w).filter(|win| win.scale.fractional.is_none()) {
            win.dirty = true;
        }
    }
    fn transform_changed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: wl_output::Transform) {}
    fn frame(&mut self, _: &Connection, _: &QueueHandle<Self>, surface: &wl_surface::WlSurface, _: u32) {
        if let Some(m) = self.card.as_mut().and_then(|c| c.meter_win.as_mut()).filter(|m| &m.surface == surface) {
            m.frame_pending = false;
            if m.dirty {
                self.draw_meter();
            }
            return;
        }
        if let Some(w) = self.win_of(surface) {
            let win = self.win_mut(w).unwrap();
            win.frame_pending = false;
            if win.dirty {
                self.draw(w);
            }
        }
    }
    fn surface_enter(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: &wl_output::WlOutput) {}
    fn surface_leave(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: &wl_output::WlOutput) {}
}

impl OutputHandler for App {
    fn output_state(&mut self) -> &mut OutputState {
        &mut self.outputs
    }
    fn new_output(&mut self, _: &Connection, _: &QueueHandle<Self>, output: wl_output::WlOutput) {
        if self.crt_mode {
            crate::crt::create(self, output);
        } else {
            self.create_strip(output);
        }
    }
    fn update_output(&mut self, _: &Connection, _: &QueueHandle<Self>, output: wl_output::WlOutput) {
        let info = self.outputs.info(&output);
        let game_mode = self.svc.mango.game_mode;
        if let Some(i) = self.strips.iter().position(|s| s.output == output) {
            let s = &mut self.strips[i];
            if let Some(n) = info.as_ref().and_then(|i| i.name.clone()) {
                s.name = n;
            }
            if let Some((w, h)) = info.as_ref().and_then(|i| i.logical_size) {
                if (w as f32, h as f32) != (s.screen_width, s.screen_height) {
                    // The card open on it: its height bindings read the
                    // screen (the agent and network cards: 85% of it), so
                    // update_height runs again; its place follows the strip's
                    // next draw (cards::follow_strip).
                    if let Some(c) = self.card.as_mut().filter(|c| c.strip == i) {
                        c.win.dirty = true;
                    }
                }
                s.screen_width = w as f32;
                s.screen_height = h as f32;
                s.density = bar::density((w as f32, h as f32), info.as_ref().map_or((0, 0), |i| i.physical_size));
                // The height and the exclusive zone follow the width and the
                // pixel density (bar::ui_scale) - a new mode or scale resizes
                // the strip.
                let height = bar::strip_height(s.screen_width, s.density);
                if height != s.win.height {
                    s.win.layer.set_size(0, height);
                    s.win.layer.set_exclusive_zone(bar::exclusive_zone(height, game_mode));
                    s.win.layer.commit();
                }
            }
            s.win.dirty = true;
        }
    }
    fn output_destroyed(&mut self, _: &Connection, _: &QueueHandle<Self>, output: wl_output::WlOutput) {
        if let Some(i) = self.strips.iter().position(|s| s.output == output) {
            self.remove_strip(i);
        }
    }
}

impl App {
    /// A strip goes with its output: the card open on it closes, and the open
    /// card, a held press and the Wi-Fi connect's bar keep pointing at their
    /// strips as the later ones move down.
    fn remove_strip(&mut self, i: usize) {
        if self.card.as_ref().map_or(false, |c| c.strip == i) {
            cards::close(self);
        }
        self.strips.remove(i);
        if let Some(c) = self.card.as_mut().filter(|c| c.strip > i) {
            c.strip -= 1;
        }
        let s = &mut self.svc.wifi_card.strip;
        *s = match *s {
            Some(j) if j == i => None,
            Some(j) if j > i => Some(j - 1),
            s => s,
        };
        match self.pressed {
            Some((WinRef::Strip(j), ..)) if j == i => self.pressed = None,
            Some((WinRef::Strip(j), button, action)) if j > i => self.pressed = Some((WinRef::Strip(j - 1), button, action)),
            _ => {}
        }
    }
}

impl LayerShellHandler for App {
    fn closed(&mut self, _: &Connection, _: &QueueHandle<Self>, layer: &LayerSurface) {
        if self.card.as_ref().map_or(false, |c| &c.win.layer == layer) {
            cards::close(self);
        }
        if let Some(i) = self.strips.iter().position(|s| &s.win.layer == layer) {
            self.remove_strip(i);
        }
        let kind = self.osds.iter().find(|o| &o.win.layer == layer).map(|o| o.kind);
        self.osds.retain(|o| &o.win.layer != layer && o.dim.as_ref().map_or(true, |d| &d.layer != layer));
        // mango closes the layer surfaces of a screen that goes away. The
        // picker and polkit come back on the focused screen (their blink);
        // nothing brings the carousel's or the overview's window back, so
        // they close with it, as the card does: left open with no window,
        // the next SUPER+W or SUPER+A only "closed" them. The overview has
        // a window per screen and closes with the last one.
        match kind {
            Some(crate::osd::OsdKind::Wallpaper) => crate::wallpaper::close(self),
            Some(crate::osd::OsdKind::Overview(_)) if !self.osds.iter().any(|o| matches!(o.kind, crate::osd::OsdKind::Overview(_))) => crate::overview::close(self),
            _ => {}
        }
    }
    fn configure(&mut self, _: &Connection, _: &QueueHandle<Self>, layer: &LayerSurface, c: LayerSurfaceConfigure, _: u32) {
        if crate::osd::configure_dim(self, layer, c.new_size) {
            return;
        }
        let w = if let Some(i) = self.strips.iter().position(|s| &s.win.layer == layer) {
            WinRef::Strip(i)
        } else if self.card.as_ref().map_or(false, |k| &k.win.layer == layer) {
            WinRef::Card
        } else if let Some(o) = self.osds.iter().find(|o| &o.win.layer == layer) {
            WinRef::Osd(o.kind)
        } else if let Some(i) = self.crts.iter().position(|c| &c.win.layer == layer) {
            crate::crt::configured(self, i);
            WinRef::Crt(i)
        } else if let Some(i) = self.reveals.iter().position(|r| &r.win.layer == layer) {
            WinRef::Reveal(i)
        } else {
            return;
        };
        let win = self.win_mut(w).unwrap();
        // The size it asked for keeps its layout size; another one (a
        // surface anchored to the screen's edges) is that size / zoom.
        let asked = real_size(win.width, win.height, win.zoom);
        if c.new_size.0 > 0 {
            win.real.0 = c.new_size.0;
            if c.new_size.0 != asked.0 {
                win.width = (c.new_size.0 as f32 / win.zoom).round() as u32;
            }
        }
        if c.new_size.1 > 0 {
            win.real.1 = c.new_size.1;
            if c.new_size.1 != asked.1 {
                win.height = (c.new_size.1 as f32 / win.zoom).round() as u32;
            }
        }
        win.configured = true;
        win.dirty = true;
        if !win.frame_pending {
            self.draw(w);
        }
    }
}

impl SeatHandler for App {
    fn seat_state(&mut self) -> &mut SeatState {
        &mut self.seats
    }
    fn new_seat(&mut self, _: &Connection, _: &QueueHandle<Self>, _: WlSeat) {}
    fn new_capability(&mut self, _: &Connection, qh: &QueueHandle<Self>, seat: WlSeat, cap: Capability) {
        if cap == Capability::Pointer && self.pointer.is_none() {
            if let Ok(p) = self.seats.get_pointer(qh, &seat) {
                let dev = self.cursor_shapes.as_ref().map(|m| m.get_shape_device(&p, qh));
                self.pointer = Some((p, dev));
            }
        }
        if cap == Capability::Keyboard && self.keyboard.is_none() {
            // A held key repeats at the compositor's repeat_info (mango: 50
            // a second after 300 ms), as QtWayland repeats it, and the key
            // handlers take every repeat as a press: sctk's repeat timer
            // feeds them through the same path.
            let repeat = Box::new(|app: &mut App, _: &WlKeyboard, event: KeyEvent| {
                app.key_repeat = true;
                app.key(event);
                app.key_repeat = false;
            });
            self.keyboard = self.seats.get_keyboard_with_repeat(qh, &seat, None, self.handle.clone(), repeat).ok();
        }
    }
    fn remove_capability(&mut self, _: &Connection, _: &QueueHandle<Self>, _: WlSeat, cap: Capability) {
        if cap == Capability::Pointer {
            if let Some((p, dev)) = self.pointer.take() {
                if let Some(d) = dev {
                    d.destroy();
                }
                p.release();
            }
        }
        if cap == Capability::Keyboard {
            if let Some(k) = self.keyboard.take() {
                k.release();
            }
        }
    }
    fn remove_seat(&mut self, _: &Connection, _: &QueueHandle<Self>, _: WlSeat) {}
}

impl KeyboardHandler for App {
    fn enter(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &WlKeyboard, surface: &wl_surface::WlSurface, _: u32, _: &[u32], _: &[Keysym]) {
        self.kbd_focus = self.win_of(surface);
    }
    fn leave(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &WlKeyboard, _: &wl_surface::WlSurface, _: u32) {
        self.kbd_focus = None;
    }
    fn press_key(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &WlKeyboard, _: u32, event: KeyEvent) {
        self.key(event);
    }
    fn release_key(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &WlKeyboard, _: u32, _: KeyEvent) {}
    fn update_modifiers(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &WlKeyboard, _: u32, m: Modifiers, _: u32) {
        self.shift = m.shift;
        self.mods = Mods { shift: m.shift, ctrl: m.ctrl, alt: m.alt };
        if let Some(c) = &mut self.card {
            c.shift = m.shift;
        }
    }
    fn update_keymap(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &WlKeyboard, keymap: Keymap<'_>) {
        self.latin.keymap = std::ffi::CString::new(keymap.as_string()).ok();
        self.latin.found.clear();
    }
}

impl PointerHandler for App {
    fn pointer_frame(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &WlPointer, events: &[PointerEvent]) {
        for e in events {
            if self.card.as_ref().map_or(false, |c| c.win.layer.wl_surface() == &e.surface) && self.pressed.is_none() && !cards::grabbing(self) {
                // Around the card, a press dismisses it and the wheel is
                // eaten; the pointer is not over the card there. (A drag that
                // started on the card keeps going.) Only the left, right and
                // middle buttons dismiss: a side button reaches nothing.
                let zoom = self.card.as_ref().map_or(1.0, |c| c.win.zoom);
                let (x, y) = (e.position.0 as f32 / zoom, e.position.1 as f32 / zoom);
                if !matches!(e.kind, PointerEventKind::Leave { .. }) && !cards::inside(self, x, y) {
                    match e.kind {
                        PointerEventKind::Press { button: BTN_LEFT | BTN_RIGHT | BTN_MIDDLE, .. } => cards::close(self),
                        PointerEventKind::Enter { serial } => {
                            self.enter_serial = serial;
                            self.cursor = None;
                            self.set_cursor(Shape::Default);
                        }
                        PointerEventKind::Motion { .. } => {
                            if self.card.as_ref().map_or(false, |c| c.pointer.is_some()) {
                                self.set_pointer(WinRef::Card, None);
                                self.win_mut(WinRef::Card).unwrap().dirty = true;
                                self.set_cursor(Shape::Default);
                            }
                        }
                        PointerEventKind::Axis { horizontal, vertical, .. } if horizontal.stop || vertical.stop => self.end_finger_scroll(),
                        _ => {}
                    }
                    continue;
                }
            }
            if let Some(k) = crate::osd::is_dim(self, &e.surface) {
                // The dialog's dim: a click outside the panel. Every dim
                // takes the left button only: the others do nothing.
                match e.kind {
                    PointerEventKind::Enter { serial } => {
                        self.enter_serial = serial;
                        self.cursor = None;
                        self.set_cursor(Shape::Default);
                    }
                    PointerEventKind::Press { button: BTN_LEFT, .. } => self.pressed = Some((WinRef::Osd(k), BTN_LEFT, Action::Hover(u32::MAX))),
                    PointerEventKind::Release { button: BTN_LEFT, .. } => {
                        if self.pressed.take() == Some((WinRef::Osd(k), BTN_LEFT, Action::Hover(u32::MAX))) {
                            crate::osd::dim_clicked(self, k);
                        }
                    }
                    _ => {}
                }
                continue;
            }
            let Some(w) = self.win_of(&e.surface) else { continue };
            // The pointer in the window's layout coordinates.
            let zoom = self.win_mut(w).map_or(1.0, |win| win.zoom);
            let (x, y) = (e.position.0 as f32 / zoom, e.position.1 as f32 / zoom);
            if let WinRef::Osd(k) = w {
                if let PointerEventKind::Enter { serial } = e.kind {
                    self.enter_serial = serial;
                }
                if crate::osd::raw_pointer(self, k, &e.kind, x, y) {
                    continue;
                }
            }
            if let WinRef::Reveal(_) = w {
                continue;
            }
            if let WinRef::Crt(_) = w {
                // Qt.BlankCursor: no pointer over the picture while it collapses.
                if let (PointerEventKind::Enter { serial }, Some((p, _))) = (&e.kind, &self.pointer) {
                    p.set_cursor(*serial, None, 0, 0);
                }
                continue;
            }
            match e.kind {
                PointerEventKind::Enter { serial } => {
                    if let WinRef::Osd(k) = w {
                        crate::osd::hover_changed(self, k, true);
                    }
                    self.enter_serial = serial;
                    self.set_pointer(w, Some((x, y)));
                    self.win_mut(w).unwrap().dirty = true;
                    // wl_pointer.enter leaves the image to the client, and
                    // mango keeps the last app's (an I-beam) until one comes:
                    // send it every time, as Qt does - also over a Hover area.
                    self.cursor = None;
                    let shape = self.cursor_at(w, self.hit_at(w, x, y));
                    self.set_cursor(shape);
                }
                PointerEventKind::Leave { .. } => {
                    if let WinRef::Osd(k) = w {
                        crate::osd::hover_changed(self, k, false);
                    }
                    self.end_finger_scroll();
                    if w == WinRef::Card {
                        cards::grab_cancel(self);
                    }
                    if self.win_mut(w).is_none() {
                        continue;
                    }
                    self.set_pointer(w, None);
                    self.win_mut(w).unwrap().dirty = true;
                    self.pressed = None;
                }
                PointerEventKind::Motion { time } => {
                    // The card's Flickable sees the move first, and past the
                    // drag distance takes the pointer from the control pressed
                    // in it (filterPointerEvent): its MouseArea is canceled.
                    if w == WinRef::Card && cards::grab_move(self, y, time) {
                        self.pressed = None;
                    }
                    if let Some((WinRef::Card, 0x110, act)) = self.pressed {
                        if w == WinRef::Card {
                            cards::drag(self, act, x);
                        }
                    }
                    let prev = self.pointer_of(w);
                    let before = prev.and_then(|(px, py)| self.hit_at(w, px, py));
                    self.set_pointer(w, Some((x, y)));
                    if let (WinRef::Osd(k), true) = (w, prev != Some((x, y))) {
                        crate::osd::moved(self, k);
                    }
                    let after = self.hit_at(w, x, y);
                    if before != after {
                        self.win_mut(w).unwrap().dirty = true;
                        if let WinRef::Osd(k) = w {
                            crate::osd::hovered(self, k, after);
                        }
                    }
                    let shape = self.cursor_at(w, after);
                    self.set_cursor(shape);
                }
                PointerEventKind::Press { button, time, .. } => {
                    // The card itself and its controls take the left button
                    // only: a right or middle press falls through to the
                    // surface under the card and closes it - unless the
                    // control there takes that button: a volume slider the
                    // right one (its mute), the Wi-Fi password field the
                    // middle one (the primary selection's paste).
                    if w == WinRef::Card && matches!(button, BTN_RIGHT | BTN_MIDDLE) {
                        let takes = match (self.card.as_ref().map(|c| c.kind), self.hit_at(w, x, y)) {
                            (Some(cards::CardKind::Audio), Some(Action::Card(c))) => button == BTN_RIGHT && crate::audio_card::is_slider(c),
                            (Some(cards::CardKind::Wifi), Some(Action::Card(crate::wifi_card::INPUT))) => button == BTN_MIDDLE,
                            _ => false,
                        };
                        if !takes {
                            cards::close(self);
                            continue;
                        }
                    }
                    // The Flickable under a left press begins a drag, on its own
                    // area or filtering a control's press (cards::grab).
                    if w == WinRef::Card && button == BTN_LEFT {
                        let on_control = matches!(self.hit_at(w, x, y), Some(Action::Card(_)));
                        cards::grab(self, x, y, time, on_control);
                    }
                    self.pressed = self.hit_at(w, x, y).map(|a| (w, button, a));
                    if let (WinRef::Osd(k), Some(Action::Card(code))) = (w, self.hit_at(w, x, y)) {
                        if let Some(o) = self.osd_mut(k) {
                            o.st.pressed = Some(code);
                            o.win.dirty = true;
                        }
                    }
                    if let (WinRef::Card, Some(a)) = (w, self.hit_at(w, x, y)) {
                        cards::press(self, a, x, button);
                    }
                }
                PointerEventKind::Axis { time, horizontal, vertical, source } => {
                    // Qt's angleDelta (QtWayland's FrameData::angleDelta), positive
                    // away from the user: 120 a notch, else a continuous axis'
                    // value times -12, rounded.
                    let notches = vertical.discrete != 0 || horizontal.discrete != 0;
                    let angle = |a: &AxisScroll| if notches { -(a.discrete as f32) * 120.0 } else { (-(a.absolute as f32) * 12.0 + 0.5).floor() };
                    let (dx, dy) = (angle(&horizontal), angle(&vertical));
                    // A finger's scroll on a touchpad is a pixelDelta in
                    // ScrollBegin / ScrollUpdate / ScrollEnd phases, which a
                    // Flickable - a card's, the clipboard's list - follows 1:1,
                    // and which the carousel's WheelHandler stays active through.
                    if source == Some(wl_pointer::AxisSource::Finger) && matches!(w, WinRef::Card | WinRef::Osd(crate::osd::OsdKind::Clipboard | crate::osd::OsdKind::Wallpaper)) {
                        self.finger_scroll(w, &horizontal, &vertical, (dx, dy), time);
                        continue;
                    }
                    if horizontal.stop || vertical.stop {
                        self.end_finger_scroll();
                    }
                    // The carousel's WheelHandler reads both axes; QtWayland
                    // sends no event for a frame whose angleDelta is null.
                    if w == WinRef::Osd(crate::osd::OsdKind::Wallpaper) {
                        if (dx, dy) != (0.0, 0.0) {
                            crate::wallpaper::wheel(self, dx, dy);
                        }
                        continue;
                    }
                    if dy != 0.0 {
                        match w {
                            WinRef::Card => cards::wheel(self, dy, time),
                            WinRef::Osd(k) => crate::osd::wheel(self, k, dy, time),
                            WinRef::Crt(_) | WinRef::Reveal(_) => {}
                            WinRef::Strip(i) => {
                                if let Some(act) = self.hit_at(w, x, y) {
                                    bar::wheel(self, i, act, dy);
                                }
                            }
                        }
                    }
                }
                PointerEventKind::Release { button, time, .. } => {
                    // The Flickable takes the release first: a flick, or back
                    // onto a whole pixel.
                    if w == WinRef::Card && button == BTN_LEFT {
                        cards::grab_end(self, y, time);
                    }
                    if let WinRef::Osd(k) = w {
                        if let Some(o) = self.osd_mut(k) {
                            o.st.pressed = None;
                            o.win.dirty = true;
                        }
                    }
                    // MouseArea.onClicked: released over the widget it was pressed on.
                    if let Some((pw, pb, action)) = self.pressed.take() {
                        if pw == w && pb == button && self.hit_at(w, x, y) == Some(action) {
                            match w {
                                WinRef::Strip(i) => bar::activate(self, i, action, button),
                                WinRef::Card => cards::click(self, action, button),
                                WinRef::Osd(k) => crate::osd::click(self, k, action, button),
                                WinRef::Crt(_) | WinRef::Reveal(_) => {}
                            }
                        }
                    }
                }
            }
        }
    }
}

impl ShmHandler for App {
    fn shm_state(&mut self) -> &mut Shm {
        &mut self.shm
    }
}

impl ProvidesRegistryState for App {
    fn registry(&mut self) -> &mut RegistryState {
        &mut self.registry
    }
    registry_handlers![OutputState, SeatState];
}

/// delegate_keyboard!, except for one event. sctk 0.19 drops every press of a
/// repeating key while the compositor has repeat turned off (repeat_rate 0:
/// its key handler returns before press_key), where QtWayland just does not
/// repeat. Off becomes a delay of 24 days, so the presses come through. The
/// raw modifier state is noted for LatinKeys on the way.
impl Dispatch<WlKeyboard, KeyboardData<App>> for App {
    fn event(app: &mut App, kbd: &WlKeyboard, event: wl_keyboard::Event, data: &KeyboardData<App>, conn: &Connection, qh: &QueueHandle<App>) {
        let event = match event {
            wl_keyboard::Event::RepeatInfo { rate: 0, .. } => wl_keyboard::Event::RepeatInfo { rate: 1, delay: i32::MAX },
            e => e,
        };
        if let wl_keyboard::Event::Modifiers { mods_depressed, mods_latched, mods_locked, group, .. } = event {
            app.latin.mods = [mods_depressed, mods_latched, mods_locked, group];
        }
        <SeatState as Dispatch<WlKeyboard, KeyboardData<App>, App>>::event(app, kbd, event, data, conn, qh)
    }
}

/// QXkbCommon::lookupLatinKeysym, for the Ctrl shortcuts of App::key: the
/// first Latin-1 keysym the key has in the other layouts, in their order, at
/// the level the modifiers give - unless a key of a layout before that one
/// gives the same keysym. It needs the keymap and the modifier state, which
/// sctk keeps to itself: the keymap's text is kept (41 KB for us,es,ru) and
/// compiled only to answer (0.7 ms; compiled it holds 180 KB), and the
/// answers are kept until the next keymap.
#[derive(Default)]
struct LatinKeys {
    keymap: Option<std::ffi::CString>,
    /// wl_keyboard.modifiers: depressed, latched, locked, the layout.
    mods: [u32; 4],
    found: HashMap<(u32, [u32; 4]), Option<u32>>,
}

impl LatinKeys {
    fn lookup(&mut self, keycode: u32) -> Option<u32> {
        let text = self.keymap.as_ref()?;
        if self.found.len() >= 64 {
            self.found.clear();
        }
        let mods = self.mods;
        *self.found.entry((keycode, mods)).or_insert_with(|| unsafe { latin_keysym(text, keycode, mods) })
    }
}

/// QXkbCommon's isLatin1.
fn is_latin1(sym: u32) -> bool {
    (0x20..=0xff).contains(&sym)
}

#[link(name = "xkbcommon")]
extern "C" {
    fn xkb_context_new(flags: std::ffi::c_int) -> *mut std::ffi::c_void;
    fn xkb_context_unref(context: *mut std::ffi::c_void);
    fn xkb_keymap_new_from_string(context: *mut std::ffi::c_void, string: *const std::ffi::c_char, format: std::ffi::c_int, flags: std::ffi::c_int) -> *mut std::ffi::c_void;
    fn xkb_keymap_unref(keymap: *mut std::ffi::c_void);
    fn xkb_keymap_num_layouts_for_key(keymap: *mut std::ffi::c_void, key: u32) -> u32;
    fn xkb_keymap_key_get_syms_by_level(keymap: *mut std::ffi::c_void, key: u32, layout: u32, level: u32, syms_out: *mut *const u32) -> std::ffi::c_int;
    fn xkb_keymap_min_keycode(keymap: *mut std::ffi::c_void) -> u32;
    fn xkb_keymap_max_keycode(keymap: *mut std::ffi::c_void) -> u32;
    fn xkb_state_new(keymap: *mut std::ffi::c_void) -> *mut std::ffi::c_void;
    fn xkb_state_unref(state: *mut std::ffi::c_void);
    fn xkb_state_update_mask(state: *mut std::ffi::c_void, depressed: u32, latched: u32, locked: u32, depressed_layout: u32, latched_layout: u32, locked_layout: u32) -> std::ffi::c_int;
    fn xkb_state_key_get_one_sym(state: *mut std::ffi::c_void, key: u32) -> u32;
    fn xkb_state_key_get_layout(state: *mut std::ffi::c_void, key: u32) -> u32;
    fn xkb_state_key_get_level(state: *mut std::ffi::c_void, key: u32, layout: u32) -> u32;
}

/// The lookup itself, on a keymap compiled from the compositor's text (it
/// includes nothing: no include paths, no environment names).
unsafe fn latin_keysym(text: &std::ffi::CStr, keycode: u32, [depressed, latched, locked, layout_now]: [u32; 4]) -> Option<u32> {
    const NO_DEFAULT_INCLUDES_OR_ENVIRONMENT: std::ffi::c_int = 3;
    const KEYMAP_FORMAT_TEXT_V1: std::ffi::c_int = 1;
    let context = xkb_context_new(NO_DEFAULT_INCLUDES_OR_ENVIRONMENT);
    if context.is_null() {
        return None;
    }
    let keymap = xkb_keymap_new_from_string(context, text.as_ptr(), KEYMAP_FORMAT_TEXT_V1, 0);
    xkb_context_unref(context);
    if keymap.is_null() {
        return None;
    }
    let (state, query) = (xkb_state_new(keymap), xkb_state_new(keymap));
    let mut found = None;
    if !state.is_null() && !query.is_null() {
        xkb_state_update_mask(state, depressed, latched, locked, 0, 0, layout_now);
        let current = xkb_state_key_get_layout(state, keycode);
        for layout in (0..xkb_keymap_num_layouts_for_key(keymap, keycode)).filter(|&l| l != current) {
            let level = xkb_state_key_get_level(state, keycode, layout);
            let mut syms: *const u32 = std::ptr::null();
            if xkb_keymap_key_get_syms_by_level(keymap, keycode, layout, level, &mut syms) == 1 && is_latin1(*syms) {
                found = Some((layout, *syms));
                break;
            }
        }
        // Unique: no key gives it in a layout before that one (with the
        // latched and locked modifiers only), as Qt checks.
        if let Some((layout, sym)) = found {
            let (min, max) = (xkb_keymap_min_keycode(keymap), xkb_keymap_max_keycode(keymap));
            let taken = (0..layout).any(|before| {
                xkb_state_update_mask(query, 0, latched, locked, 0, 0, before);
                (min..max).any(|code| xkb_state_key_get_one_sym(query, code) == sym)
            });
            if taken {
                found = None;
            }
        }
    }
    xkb_state_unref(state);
    xkb_state_unref(query);
    xkb_keymap_unref(keymap);
    found.map(|(_, sym)| sym)
}

delegate_compositor!(App);
smithay_client_toolkit::delegate_subcompositor!(App);
delegate_output!(App);
delegate_layer!(App);
delegate_seat!(App);
delegate_pointer!(App);
delegate_shm!(App);
delegate_registry!(App);
