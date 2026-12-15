// Resolution-independent line icons (all 62 KUI Glyphs on the 24x24 grid),
// spinner, countdown ring, and reversible icon morph.
// Exact 1:1 vector geometry extracted from KUI registry/src/primitives/glyph.rs.

namespace kui;

import std;
import math;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.element;

enum Glyph {
    More,
    Arrow,
    ArrowUp,
    Send,
    Down,
    Up,
    Check,
    Close,
    Menu,
    Play,
    Pause,
    Plus,
    Minus,
    Copy,
    Link,
    Archive,
    Undo,
    Redo,
    Comment,
    Mic,
    Search,
    Slash,
    ZoomIn,
    ZoomOut,
    Fit,
    Lock,
    Eye,
    Pin,
    Trash,
    Clock,
    Download,
    Edit,
    Globe,
    Save,
    Sun,
    Moon,
    Bell,
    BellOff,
    Heart,
    User,
    Folder,
    FolderKanban,
    ClosedFolder,
    FolderCheck,
    HelpCircle,
    FileText,
    SmilePlus,
    Celebrate,
    Like,
    Bulb,
    Curious,
    Rocket,
    Monitor,
    Settings,
    Card,
    LogOut,
    Spinner,
    Alert,
    Book,
    Plane,
    Wallet,
    Bag,
}

fn glyph_svg(g: Glyph) -> const u8[:] {
    match g {
        More => "<path d=\"M4 12 L6 12 M11 12 L13 12 M18 12 L20 12\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Arrow => "<path d=\"M5 12 L19 12 M13 6 L19 12 L13 18\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        ArrowUp => "<path d=\"M12 19 L12 5 M5 12 L12 5 L19 12\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Send => "<path d=\"M3 10 L21 3 L16 21 L11 14 L3 10 M11 14 L21 3\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Down => "<path d=\"M5 9 L12 16 L19 9\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Up => "<path d=\"M5 15 L12 8 L19 15\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Check => "<path d=\"M3 12 L9 18 L21 5\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Close => "<path d=\"M5 5 L19 19 M5 19 L19 5\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Menu => "<path d=\"M3 6 L21 6 M3 12 L21 12 M3 18 L21 18\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Play => "<path d=\"M6 3 L21 12 L6 21 L6 3\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Pause => "<path d=\"M8 4 L8 20 M16 4 L16 20\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Plus => "<path d=\"M4 12 L20 12 M12 4 L12 20\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Minus => "<path d=\"M4 12 L20 12\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Copy => "<path d=\"M8 7 L21 7 L21 21 L8 21 L8 7 M4 16 L3 16 L3 3 L16 3 L16 4\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Link => "<path d=\"M10 15 L8 17 L6 18 L4 17 L3 15 L3 13 L8 8 L10 8 M14 9 L16 7 L18 6 L20 7 L21 9 L21 11 L16 16 L14 16 M8 15 L16 8\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Archive => "<path d=\"M3 4 L21 4 L21 9 L3 9 L3 4 M5 10 L5 21 L19 21 L19 10 M10 12 L14 12\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Undo => "<path d=\"M3 5 L3 11 L9 11 M3 11 L7 7 L12 6 L16 7 L19 10 L20 14 L19 17\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Redo => "<path d=\"M21 5 L21 11 L15 11 M21 11 L17 7 L12 6 L8 7 L5 10 L4 14 L5 17\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Comment => "<path d=\"M3 4 L21 4 L21 17 L10 17 L4 21 L4 17 L3 17 L3 4\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Mic => "<path d=\"M12 2 L14.1 2.8 L15 5 L15 11 L14.1 13.2 L12 14 L9.9 13.2 L9 11 L9 5 L9.9 2.8 L12 2 M5 10 L5 11 L5.8 14.2 L8.5 17 L12 18 L15.5 17 L18.2 14.2 L19 11 L19 10 M12 18 L12 22\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Search => "<path d=\"M17 10 L16.47 12.68 L14.95 14.95 L12.68 16.47 L10 17 L7.32 16.47 L5.05 14.95 L3.53 12.68 L3 10 L3.53 7.32 L5.05 5.05 L7.32 3.53 L10 3 L12.68 3.53 L14.95 5.05 L16.47 7.32 L17 10 M14.95 14.95 L22 22\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Slash => "<path d=\"M3 3 L21 21\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        ZoomIn => "<path d=\"M17 10 L16.47 12.68 L14.95 14.95 L12.68 16.47 L10 17 L7.32 16.47 L5.05 14.95 L3.53 12.68 L3 10 L3.53 7.32 L5.05 5.05 L7.32 3.53 L10 3 L12.68 3.53 L14.95 5.05 L16.47 7.32 L17 10 M14.95 14.95 L22 22 M7 10 L13 10 M10 7 L10 13\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        ZoomOut => "<path d=\"M17 10 L16.47 12.68 L14.95 14.95 L12.68 16.47 L10 17 L7.32 16.47 L5.05 14.95 L3.53 12.68 L3 10 L3.53 7.32 L5.05 5.05 L7.32 3.53 L10 3 L12.68 3.53 L14.95 5.05 L16.47 7.32 L17 10 M14.95 14.95 L22 22 M7 10 L13 10\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Fit => "<path d=\"M3 8 L3 3 L8 3 M16 3 L21 3 L21 8 M21 16 L21 21 L16 21 M8 21 L3 21 L3 16\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Lock => "<path d=\"M4 10 L20 10 L20 21 L4 21 L4 10 M7 10 L7 7 L8 4 L11 3 L14 3 L17 5 L17 10\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        // Two concentric rings, each closed at the rightmost of 40 intervals.
        Eye => "<path d=\"M22.0000 12.0000 L21.8769 12.9386 L21.5106 13.8541 L20.9101 14.7239 L20.0902 15.5267 L19.0711 16.2426 L17.8779 16.8541 L16.5399 17.3460 L15.0902 17.7063 L13.5643 17.9261 L12.0000 18.0000 L10.4357 17.9261 L8.9098 17.7063 L7.4601 17.3460 L6.1221 16.8541 L4.9289 16.2426 L3.9098 15.5267 L3.0899 14.7239 L2.4894 13.8541 L2.1231 12.9386 L2.0000 12.0000 L2.1231 11.0614 L2.4894 10.1459 L3.0899 9.2761 L3.9098 8.4733 L4.9289 7.7574 L6.1221 7.1459 L7.4601 6.6540 L8.9098 6.2937 L10.4357 6.0739 L12.0000 6.0000 L13.5643 6.0739 L15.0902 6.2937 L16.5399 6.6540 L17.8779 7.1459 L19.0711 7.7574 L20.0902 8.4733 L20.9101 9.2761 L21.5106 10.1459 L21.8769 11.0614 L22.0000 12.0000 M15.0000 12.0000 L14.9631 12.4693 L14.8532 12.9271 L14.6730 13.3620 L14.4271 13.7634 L14.1213 14.1213 L13.7634 14.4271 L13.3620 14.6730 L12.9271 14.8532 L12.4693 14.9631 L12.0000 15.0000 L11.5307 14.9631 L11.0729 14.8532 L10.6380 14.6730 L10.2366 14.4271 L9.8787 14.1213 L9.5729 13.7634 L9.3270 13.3620 L9.1468 12.9271 L9.0369 12.4693 L9.0000 12.0000 L9.0369 11.5307 L9.1468 11.0729 L9.3270 10.6380 L9.5729 10.2366 L9.8787 9.8787 L10.2366 9.5729 L10.6380 9.3270 L11.0729 9.1468 L11.5307 9.0369 L12.0000 9.0000 L12.4693 9.0369 L12.9271 9.1468 L13.3620 9.3270 L13.7634 9.5729 L14.1213 9.8787 L14.4271 10.2366 L14.6730 10.6380 L14.8532 11.0729 L14.9631 11.5307 L15.0000 12.0000\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Pin => "<path d=\"M8 3 L19 3 L17 6 L17 11 L20 15 L6 15 L9 10 L9 6 L8 3 M13 15 L10 22\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Trash => "<path d=\"M3 6 L21 6 M8 6 L9 3 L15 3 L16 6 M5 7 L6 21 L18 21 L19 7 M10 10 L10 17 M14 10 L14 17\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Clock => "<path d=\"M21 12 L20.31 15.44 L18.36 18.36 L15.44 20.31 L12 21 L8.56 20.31 L5.64 18.36 L3.69 15.44 L3 12 L3.69 8.56 L5.64 5.64 L8.56 3.69 L12 3 L15.44 3.69 L18.36 5.64 L20.31 8.56 L21 12 M12 6 L12 12 L16 14\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Download => "<path d=\"M12 3 L12 15 M7 10 L12 15 L17 10 M3 16 L3 21 L21 21 L21 16\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Edit => "<path d=\"M4 16 L16 4 L20 8 L8 20 L3 21 L4 16 M13 7 L17 11\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Globe => "<path d=\"M21 12 L20.31 15.44 L18.36 18.36 L15.44 20.31 L12 21 L8.56 20.31 L5.64 18.36 L3.69 15.44 L3 12 L3.69 8.56 L5.64 5.64 L8.56 3.69 L12 3 L15.44 3.69 L18.36 5.64 L20.31 8.56 L21 12 M3 12 L21 12 M12 3 L8 7 L7 12 L8 17 L12 21 L16 17 L17 12 L16 7 L12 3\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Save => "<path d=\"M3 3 L17 3 L21 7 L21 21 L3 21 L3 3 M7 4 L7 9 L16 9 L16 4 M7 20 L7 14 L17 14 L17 20\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Sun => "<path d=\"M17 12 L16.62 13.91 L15.54 15.54 L13.91 16.62 L12 17 L10.09 16.62 L8.46 15.54 L7.38 13.91 L7 12 L7.38 10.09 L8.46 8.46 L10.09 7.38 L12 7 L13.91 7.38 L15.54 8.46 L16.62 10.09 L17 12 M12 1 L12 4 M12 20 L12 23 M1 12 L4 12 M20 12 L23 12 M4 4 L6 6 M18 18 L20 20 M4 20 L6 18 M18 6 L20 4\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Moon => "<path d=\"M17 16 L20 15 L22 13 L21 17 L18 20 L14 22 L10 22 L6 20 L3 17 L2 12 L3 8 L6 4 L10 2 L9 5 L9 9 L11 13 L14 15 L17 16\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Bell => "<path d=\"M3 18 L5 15 L6 8 L8 5 L12 4 L16 5 L18 8 L19 15 L21 18 L3 18 M10 21 L12 22 L14 21\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        BellOff => "<path d=\"M3 18 L5 15 L6 8 M10 4 L14 4 L17 7 L19 15 M21 18 L3 18 M10 21 L12 22 L14 21 M2 2 L22 22\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Heart => "<path d=\"M12 21 L3 12 L2 8 L3 5 L6 3 L9 3 L12 6 L15 3 L18 3 L21 5 L22 8 L21 12 L12 21\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        User => "<path d=\"M13 7 L12.7 8.53 L11.83 9.83 L10.53 10.7 L9 11 L7.47 10.7 L6.17 9.83 L5.3 8.53 L5 7 L5.3 5.47 L6.17 4.17 L7.47 3.3 L9 3 L10.53 3.3 L11.83 4.17 L12.7 5.47 L13 7 M2 21 L3 17 L6 14 L12 14 L15 17 M19 9 L19 15 M16 12 L22 12\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Folder => "<path d=\"M2 6 L9 6 L11 8 L22 8 L20 20 L3 20 L2 6\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        FolderKanban => "<path d=\"M4 4 L8.5 4 L9.5 4.4 L11.5 7 L20 7 L21.4 7.6 L22 9 L22 19 L21.4 20.4 L20 21 L4 21 L2.6 20.4 L2 19 L2 6 L2.6 4.6 L4 4 M8 10.5 L8 15.5 M12 10.5 L12 13 M16 10.5 L16 17\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        ClosedFolder => "<path d=\"M4 4 L8.5 4 L9.5 4.4 L11.5 7 L20 7 L21.4 7.6 L22 9 L22 19 L21.4 20.4 L20 21 L4 21 L2.6 20.4 L2 19 L2 6 L2.6 4.6 L4 4\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        FolderCheck => "<path d=\"M4 4 L8.5 4 L9.5 4.4 L11.5 7 L20 7 L21.4 7.6 L22 9 L22 19 L21.4 20.4 L20 21 L4 21 L2.6 20.4 L2 19 L2 6 L2.6 4.6 L4 4 M8 14 L10.8 16.8 L16.4 11.1\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        HelpCircle => "<path d=\"M12 2 L15.8 2.8 L19.1 4.9 L21.2 8.2 L22 12 L21.2 15.8 L19.1 19.1 L15.8 21.2 L12 22 L8.2 21.2 L4.9 19.1 L2.8 15.8 L2 12 L2.8 8.2 L4.9 4.9 L8.2 2.8 L12 2 M9.1 9.3 L9.7 7.8 L11 7.1 L13 7.2 L14.4 8.1 L14.9 9.4 L14.4 10.9 L12.6 12.1 L12 13.3 M12 16.4 L12 16.9\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        FileText => "<path d=\"M6 2 L14 2 L20 8 L20 20 L19.5 21.4 L18 22 L6 22 L4.6 21.5 L4 20 L4 4 L4.5 2.6 L6 2 M14 2.5 L14 7 L14.3 8 L15.3 8.5 L19.5 8.5 M7.5 8.5 L10.5 8.5 M7.5 12.5 L16.5 12.5 M7.5 16.5 L16.5 16.5\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        SmilePlus => "<path d=\"M19 11 L19 14 L17 18 L13 20 L9 20 L5 18 L3 14 L3 10 L5 6 L9 4 L12 4 M7 10 L8 10 M13 10 L14 10 M7 14 L9 16 L12 16 L14 14 M18 2 L18 8 M15 5 L21 5\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Celebrate => "<path d=\"M3 21 L7 9 L15 17 L3 21 M6 14 L10 18 M10 6 L12 3 M15 10 L18 7 L20 7 M16 14 L21 13 M15 3 L16 4 L15 7 M20 3 L21 3\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Like => "<path d=\"M3 10 L7 10 L7 21 L3 21 L3 10 M7 11 L11 7 L12 3 L14 3 L15 5 L14 10 L20 10 L21 12 L19 20 L17 21 L11 21 L7 19\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Bulb => "<path d=\"M9 17 L8 15 L6 12 L5.5 9 L6 6 L8.5 3.5 L12 2.5 L15.5 3.5 L18 6 L18.5 9 L18 12 L16 15 L15 17 L9 17 M9 19 L15 19 M10 21 L14 21\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Curious => "<path d=\"M7 5 L10 3 L14 3 L17 5 L18 8 L17 10 L13 13 L12 15 M12 18 L12 19 M4 5 L2 9 L2 14 L4 18 L8 21 L13 22 L18 20 L21 16 L22 11 L21 8\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Rocket => "<path d=\"M5 14 L8 9 L13 5 L17 3 L21 3 L21 7 L19 12 L14 17 L10 19 L5 14 M7 10 L4 10 L2 14 L5 14 M14 16 L14 20 L10 22 L10 19 M6 18 L3 21 M14 7 L16 7 L17 9 L16 10 L14 10 L13 9 L14 7\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Monitor => "<path d=\"M3 4 L21 4 L21 16 L3 16 L3 4 M12 16 L12 20 M8 21 L16 21\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Settings => "<path d=\"M9 3 L14 3 L15 6 L18 6 L20 9 L18.5 12 L20 15 L18 18 L15 18 L14 21 L9 21 L8 18 L5 18 L3 15 L5 12 L3 9 L5 6 L8 6 L9 3 M9 11 L10 9 L13 9 L15 11 L15 13 L13 15 L10 15 L9 13 L9 11\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Card => "<path d=\"M2 5 L22 5 L22 19 L2 19 L2 5 M2 10 L22 10 M6 15 L10 15\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        LogOut => "<path d=\"M9 3 L4 3 L4 21 L9 21 M10 12 L21 12 M16 7 L21 12 L16 17\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Spinner => "<path d=\"M12 3 L16 4 L19 7 L21 11 L21 14\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Alert => "<path d=\"M12 4 L12 14 M12 19 L12 20\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Book => "<path d=\"M3 4 L10 4 L12 6 L14 4 L21 4 L21 19 L14 19 L12 21 L10 19 L3 19 L3 4\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Plane => "<path d=\"M17.8 19.2 L16 11 L19.5 7.5 L21 5 L21 3 L19 4 L16.5 5.5 L13 8 L4.8 6.2 L4 7 L9 12 L7 15 L4 15 L3 16 L6 18 L8 21 L9 20 L9 17 L12 15 L16.3 20.3 L17.8 19.2\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Wallet => "<path d=\"M21 12 L21 7 L5 7 L5 3 L19 3 L19 7 M3 5 L3 19 L5 21 L21 21 L21 17 M18 12 L18 16 L22 16 L22 12 L18 12\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Bag => "<path d=\"M6 2 L3.6 2.7 L3 4 L3 6 L21 6 L21 4 L20.4 2.7 L18 2 L6 2 M3 6 L3 19 L4 20.8 L6 21.6 L18 21.6 L20 20.8 L21 19 L21 6 M8.8 6 L8.8 4.6 L9.5 3.3 L12 2.6 L14.5 3.3 L15.2 4.6 L15.2 6\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
    }
}

fn glyph_icon(ui: kui_ui::Ui&, g: Glyph, size_px: f32, color: kgpui::Hsla) -> kui_ui::El {
    kui_ui::svg_el(ui, glyph_svg(g), size_px, 24.0, color)
}

fn glyph_spinner(ui: kui_ui::Ui&, size_px: f32, phase: f32, color: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = size_px * 0.5;
    let cy = size_px * 0.5;
    let r = size_px * 0.36;
    let a0 = phase * TAU;
    pb.add_arc(cx, cy, r, a0, a0 + TAU * 31.0 / 42.0, 31);
    pb.stroke_into(dl, 1.6, color, true);
    kui_ui::canvas_el(ui, size_px, size_px, dl.vertices)
}

fn glyph_countdown_ring(ui: kui_ui::Ui&, size_px: f32, fraction: f32, track: kgpui::Hsla, fill: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = size_px * 0.5;
    let cy = size_px * 0.5;
    let r = size_px * 0.40;
    let sw = max(1.8, size_px * 0.10);
    pb.add_circle(cx, cy, r, 24);
    pb.stroke_into(dl, sw, track, true);
    let f = kui_ui::clamp01(fraction);
    if f > 0.005 {
        pb.reset();
        let a0 = -(PI as f32) * 0.5;
        pb.add_arc(cx, cy, r, a0, a0 + f * TAU, 24);
        pb.stroke_into(dl, sw, fill, true);
    }
    kui_ui::canvas_el(ui, size_px, size_px, dl.vertices)
}

fn morph_mix_f(a: f32, b: f32, t: f32) -> f32 { a + (b - a) * t }

fn morph_rot_pt(x: f32, y: f32, cx: f32, cy: f32, ang: f32) -> f32, f32 {
    let s = sin(ang);
    let c = cos(ang);
    return cx + (x - cx) * c - (y - cy) * s, cy + (x - cx) * s + (y - cy) * c;
}

fn morph_g_pt(x: f32, y: f32, sc: f32) -> kgpui::Point {
    kgpui::Point { x: x * sc, y: y * sc }
}

fn morph_stroke_line(pb: kui_ui::PathBuilder&, dl: kui_ui::DrawList&, x0: f32, y0: f32, x1: f32, y1: f32, sc: f32, sw: f32, col: kgpui::Hsla) {
    if col.a <= 0.002 { return; }
    pb.reset();
    pb.move_to(morph_g_pt(x0, y0, sc));
    pb.line_to(morph_g_pt(x1, y1, sc));
    pb.stroke_into(dl, sw, col, true);
}

fn morph_stroke_progress(pb: kui_ui::PathBuilder&, dl: kui_ui::DrawList&, pts: const kgpui::Point[:], progress: f32, sw: f32, col: kgpui::Hsla) {
    if pts.len < 2 || progress <= 0.001 || col.a <= 0.002 { return; }
    var total: f32 = 0.0;
    for i in 0..pts.len - 1 {
        let dx = pts[i + 1].x - pts[i].x;
        let dy = pts[i + 1].y - pts[i].y;
        total += sqrt(dx * dx + dy * dy);
    }
    var left = total * kui_ui::clamp01(progress);
    pb.reset();
    pb.move_to(pts[0]);
    for i in 0..pts.len - 1 {
        let a = pts[i];
        let b = pts[i + 1];
        let dx = b.x - a.x;
        let dy = b.y - a.y;
        let seg = sqrt(dx * dx + dy * dy);
        if left < seg && seg > 0.0001 {
            let f = left / seg;
            pb.line_to(kgpui::Point { x: a.x + dx * f, y: a.y + dy * f });
            break;
        }
        pb.line_to(b);
        left -= seg;
    }
    pb.stroke_into(dl, sw, col, true);
}

// Pair-specific paths from glyph.rs::morph_mark, in 24-unit coordinates.
fn morph_mark_canvas(
    ui: kui_ui::Ui&,
    pair_a: Glyph,
    pair_b: Glyph,
    t_in: f32,
    age: f32,
    side: f32,
    ink: kgpui::Hsla,
    accent: kgpui::Hsla,
    surface: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let t = kui_ui::clamp01(t_in);
    let sc = side / 24.0;
    let sw = 1.75 * sc;

    if pair_a == Glyph.Menu && pair_b == Glyph.Close {
        let signs: f32[2] = [-1.0, 1.0];
        for j in signs {
            let y = 12.0 + j * 5.0 * (1.0 - t);
            let ang = -j * t * (PI * 0.25);
            let ax, ay = morph_rot_pt(4.0, y, 12.0, y, ang);
            let bx, by = morph_rot_pt(20.0, y, 12.0, y, ang);
            morph_stroke_line(pb, dl, ax, ay, bx, by, sc, sw, ink);
        }
        morph_stroke_line(pb, dl, morph_mix_f(4.0, 12.0, t), 12.0, morph_mix_f(20.0, 12.0, t), 12.0, sc, sw, ink.opacity(1.0 - t));
    } else if pair_a == Glyph.Play && pair_b == Glyph.Pause {
        // Left half of Play -> left bar of Pause (filled quad)
        pb.reset();
        pb.move_to(morph_g_pt(morph_mix_f(5.0, 5.0, t), morph_mix_f(3.0, 4.0, t), sc));
        pb.line_to(morph_g_pt(morph_mix_f(11.5, 10.0, t), morph_mix_f(6.7, 4.0, t), sc));
        pb.line_to(morph_g_pt(morph_mix_f(11.5, 10.0, t), morph_mix_f(17.3, 20.0, t), sc));
        pb.line_to(morph_g_pt(morph_mix_f(5.0, 5.0, t), morph_mix_f(21.0, 20.0, t), sc));
        pb.close();
        pb.fill_into(dl, ink);

        // Right half of Play -> right bar of Pause (filled quad)
        pb.reset();
        pb.move_to(morph_g_pt(morph_mix_f(11.5, 14.0, t), morph_mix_f(6.7, 4.0, t), sc));
        pb.line_to(morph_g_pt(morph_mix_f(21.0, 19.0, t), morph_mix_f(12.0, 4.0, t), sc));
        pb.line_to(morph_g_pt(morph_mix_f(21.0, 19.0, t), morph_mix_f(12.0, 20.0, t), sc));
        pb.line_to(morph_g_pt(morph_mix_f(11.5, 14.0, t), morph_mix_f(17.3, 20.0, t), sc));
        pb.close();
        pb.fill_into(dl, ink);
    } else if pair_a == Glyph.Plus && pair_b == Glyph.Check {
        morph_stroke_line(pb, dl, morph_mix_f(4.0, 3.0, t), 12.0, morph_mix_f(20.0, 8.8, t), morph_mix_f(12.0, 17.8, t), sc, sw, ink);
        morph_stroke_line(pb, dl, morph_mix_f(12.0, 20.8, t), morph_mix_f(4.0, 5.8, t), morph_mix_f(12.0, 8.8, t), morph_mix_f(20.0, 17.8, t), sc, sw, ink);
    } else if pair_a == Glyph.Copy && pair_b == Glyph.Check {
        let copy_op = max(0.0, 1.0 - 1.8 * t);
        if copy_op > 0.01 {
            let cs = 1.0 - 0.3 * t;
            // Front square: (8,7)-(21,7)-(21,21)-(8,21)-(8,7)
            pb.reset();
            pb.move_to(morph_g_pt(12.0 + (8.0 - 12.0) * cs, 12.0 + (7.0 - 12.0) * cs, sc));
            pb.line_to(morph_g_pt(12.0 + (21.0 - 12.0) * cs, 12.0 + (7.0 - 12.0) * cs, sc));
            pb.line_to(morph_g_pt(12.0 + (21.0 - 12.0) * cs, 12.0 + (21.0 - 12.0) * cs, sc));
            pb.line_to(morph_g_pt(12.0 + (8.0 - 12.0) * cs, 12.0 + (21.0 - 12.0) * cs, sc));
            pb.close();
            pb.stroke_into(dl, sw, ink.opacity(copy_op), true);
            // Back corner: (4,16)-(3,16)-(3,3)-(16,3)-(16,4)
            pb.reset();
            pb.move_to(morph_g_pt(12.0 + (4.0 - 12.0) * cs, 12.0 + (16.0 - 12.0) * cs, sc));
            pb.line_to(morph_g_pt(12.0 + (3.0 - 12.0) * cs, 12.0 + (16.0 - 12.0) * cs, sc));
            pb.line_to(morph_g_pt(12.0 + (3.0 - 12.0) * cs, 12.0 + (3.0 - 12.0) * cs, sc));
            pb.line_to(morph_g_pt(12.0 + (16.0 - 12.0) * cs, 12.0 + (3.0 - 12.0) * cs, sc));
            pb.line_to(morph_g_pt(12.0 + (16.0 - 12.0) * cs, 12.0 + (4.0 - 12.0) * cs, sc));
            pb.stroke_into(dl, sw, ink.opacity(copy_op), true);
        }
        let chk_pts: kgpui::Point[3] = [morph_g_pt(3.0, 12.0, sc), morph_g_pt(9.0, 18.0, sc), morph_g_pt(21.0, 5.0, sc)];
        let chk_prog = kui_ui::clamp01((t - 0.13) / 0.87);
        morph_stroke_progress(pb, dl, chk_pts, chk_prog, 1.85 * sc, ink);
    } else if pair_a == Glyph.Down && pair_b == Glyph.Up {
        let ang = t * PI;
        let ax, ay = morph_rot_pt(5.0, 9.0, 12.0, 12.0, ang);
        let bx, by = morph_rot_pt(12.0, 16.0, 12.0, 12.0, ang);
        let cx, cy = morph_rot_pt(19.0, 9.0, 12.0, 12.0, ang);
        pb.reset();
        pb.move_to(morph_g_pt(ax, ay, sc));
        pb.line_to(morph_g_pt(bx, by, sc));
        pb.line_to(morph_g_pt(cx, cy, sc));
        pb.stroke_into(dl, sw, ink, true);
    } else if pair_a == Glyph.Sun && pair_b == Glyph.Moon {
        let rad = morph_mix_f(4.0, 8.6, t);
        pb.reset();
        pb.add_circle(12.0 * sc, 12.0 * sc, rad * sc, 48);
        pb.stroke_into(dl, sw, ink, true);
        for i in 0..8 {
            let a = i * (PI * 0.25);
            let ax, ay = morph_rot_pt(12.0, morph_mix_f(2.0, 5.0, t), 12.0, 12.0, a);
            let bx, by = morph_rot_pt(12.0, 5.0, 12.0, 12.0, a);
            morph_stroke_line(pb, dl, ax, ay, bx, by, sc, sw, ink.opacity(1.0 - t));
        }
        if t > 0.0001 {
            let d = morph_mix_f(17.2, 8.6, t);
            let q = kui_ui::clampf(d / (2.0 * rad), -1.0, 1.0);
            if q < 1.0 {
                let s2: f32 = 0.70710678;
                let ccx = 12.0 + d * s2;
                let ccy = 12.0 - d * s2;
                pb.reset();
                pb.add_circle(ccx * sc, ccy * sc, (rad + 0.7) * sc, 48);
                pb.fill_into(dl, surface);
                let mid = PI * 0.75;
                let half = acos(q);
                pb.reset();
                for j in 0..33 {
                    let ang = mid - half + 2.0 * half * (j / 32.0);
                    let px_c = (ccx + rad * cos(ang)) * sc;
                    let py_c = (ccy + rad * sin(ang)) * sc;
                    if j == 0 { pb.move_to(kgpui::Point { x: px_c, y: py_c }); }
                    else { pb.line_to(kgpui::Point { x: px_c, y: py_c }); }
                }
                pb.stroke_into(dl, sw, ink, true);
            }
        }
    } else if pair_a == Glyph.Bell && pair_b == Glyph.BellOff {
        let sway0: f32 = if age >= 0.0 && age < 0.9 { sin(age * 31.0) * exp(-4.0 * age) * 0.34 } else { 0.0 };
        let a_cl = age - 0.04;
        let sway1: f32 = if a_cl >= 0.0 && a_cl < 0.9 { sin(a_cl * 31.0) * exp(-4.0 * a_cl) * 0.34 * 1.35 } else { 0.0 };

        let bell_x: f32[10] = [3.0, 5.0, 6.0, 8.0, 12.0, 16.0, 18.0, 19.0, 21.0, 3.0];
        let bell_y: f32[10] = [18.0, 15.0, 8.0, 5.0, 4.0, 5.0, 8.0, 15.0, 18.0, 18.0];
        pb.reset();
        for i in 0..10 {
            let rx, ry = morph_rot_pt(bell_x[i], bell_y[i], 12.0, 3.0, sway0);
            if i == 0 { pb.move_to(morph_g_pt(rx, ry, sc)); }
            else { pb.line_to(morph_g_pt(rx, ry, sc)); }
        }
        pb.stroke_into(dl, sw, ink, true);

        let clap_x: f32[3] = [10.0, 12.0, 14.0];
        let clap_y: f32[3] = [21.0, 22.0, 21.0];
        pb.reset();
        for i in 0..3 {
            let rx, ry = morph_rot_pt(clap_x[i], clap_y[i], 12.0, 3.0, sway1);
            if i == 0 { pb.move_to(morph_g_pt(rx, ry, sc)); }
            else { pb.line_to(morph_g_pt(rx, ry, sc)); }
        }
        pb.stroke_into(dl, sw, ink, true);

        if t > 0.005 {
            let slash: kgpui::Point[2] = [morph_g_pt(3.0, 3.0, sc), morph_g_pt(21.0, 21.0, sc)];
            morph_stroke_progress(pb, dl, slash, t, 4.4 * sc, surface);
            morph_stroke_progress(pb, dl, slash, t, sw, ink);
        }
    } else if pair_a == Glyph.Heart && pair_b == Glyph.Heart {
        // Heart <-> Heart: parametric heart with elastic pop + danger fill
        let pop: f32 = if age >= 0.0 && age < 0.45 {
            1.0 + 0.21 * sin(age * 18.0) * exp(-6.0 * age)
        } else {
            1.0
        };
        pb.reset();
        for j in 0..80 {
            let a: f32 = j * TAU / 80.0;
            let sa = sin(a);
            let hx = 16.0 * sa * sa * sa;
            let hy = 13.0 * cos(a) - 5.0 * cos(2.0 * a) - 2.0 * cos(3.0 * a) - cos(4.0 * a);
            let px_h = (12.0 + 0.62 * hx * pop) * sc;
            let py_h = (10.5 - 0.65 * hy * pop) * sc;
            if j == 0 { pb.move_to(kgpui::Point { x: px_h, y: py_h }); }
            else { pb.line_to(kgpui::Point { x: px_h, y: py_h }); }
        }
        pb.close();
        if t < 1.0 { pb.stroke_into(dl,sw,ink.opacity(1.0-t),true); }
        if t > 0.0 { pb.fill_into(dl,accent.opacity(t)); }
        if age >= 0.0 && age < 0.55 {
            let f = kui_ui::clamp01(age/0.55);
            let fade = accent.opacity(1.0-f);
            pb.reset();
            pb.add_circle(12.0*sc,12.0*sc,(5.0+10.0*f)*sc,48);
            pb.stroke_into(dl,1.5*(1.0-f)*sc,fade,true);
            for j in 0..7 {
                let angle: f32 = j*0.8976;
                let radius: f32 = 8.0+8.0*f;
                pb.reset();
                pb.add_circle((12.0+cos(angle)*radius)*sc,(12.0+sin(angle)*radius)*sc,(1.0-f)*1.15*sc,48);
                pb.fill_into(dl,fade);
            }
        }
    } else {
        // Custom pairs keep their own outlines during the crossfade.
        return kui_ui::div(ui).relative().flex_none().size(side)
            .child(kui_ui::div(ui).absolute().inset_0().opacity(1.0-t).child(glyph_icon(ui,pair_a,side,ink)))
            .child(kui_ui::div(ui).absolute().inset_0().opacity(t).child(glyph_icon(ui,pair_b,side,ink)));
    }

    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

fn glyph_morph_mark(ui: kui_ui::Ui&, from: Glyph, to: Glyph, t: f32, size_px: f32, color: kgpui::Hsla) -> kui_ui::El {
    morph_mark_canvas(ui,from,to,t,1.0,size_px,color,color,kgpui::transparent_black())
}

// Draw the two strokes in order along the original 24-unit path.
fn glyph_reveal(ui: kui_ui::Ui&, g: Glyph, side: f32, ink: kgpui::Hsla, progress: f32) -> kui_ui::El {
    if g != Glyph.Check || progress >= 0.999 { return glyph_icon(ui,g,side,ink); }
    if progress <= 0.001 { return kui_ui::div(ui).size(side); }
    let unit = side/24.0;
    let first: f32 = 8.485281;
    let second: f32 = 17.691807;
    let distance = progress*(first+second);
    let a = min(1.0,distance/first);
    let b = max(0.0,(distance-first)/second);
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(3.0*unit,12.0*unit));
    pb.line_to(kui_ui::point((3.0+6.0*a)*unit,(12.0+6.0*a)*unit));
    if b > 0.0 { pb.line_to(kui_ui::point((9.0+12.0*b)*unit,(18.0-13.0*b)*unit)); }
    pb.stroke_into(dl,1.8*unit,ink,true);
    kui_ui::canvas_el(ui,side,side,dl.vertices)
}

// Rotated Down chevron (0 rad = pointing down, PI rad = pointing up) matching Rust `glyph::transformed(Glyph::Down, ...)`.
fn glyph_chevron_rotated(ui: kui_ui::Ui&, size_px: f32, color: kgpui::Hsla, angle: f32) -> kui_ui::El {
    let sc = size_px / 24.0;
    let sw = 1.8 * sc;
    let cx: f32 = 12.0;
    let cy: f32 = 12.0;
    let x0, y0 = morph_rot_pt(6.0, 9.0, cx, cy, angle);
    let x1, y1 = morph_rot_pt(12.0, 15.0, cx, cy, angle);
    let x2, y2 = morph_rot_pt(18.0, 9.0, cx, cy, angle);
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(x0 * sc, y0 * sc));
    pb.line_to(kui_ui::point(x1 * sc, y1 * sc));
    pb.line_to(kui_ui::point(x2 * sc, y2 * sc));
    pb.stroke_into(dl, sw, color, true);
    kui_ui::canvas_el(ui, size_px, size_px, dl.vertices)
}
