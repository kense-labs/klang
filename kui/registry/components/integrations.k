// Integrations — App directory with sticky filter bar, live search, Request popover,
// 22 multicolor brand connectors across Popular/Google/Communication categories,
// dynamic collapsible overflow groups, loading skeletons, empty states, keyboard
// navigation, and right-hand OAuth permissions inspector inside AppShell.
// 1:1 source-level pure-K port of KUI registry/src/components/integrations.rs.

namespace kui_integrations;

import std;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.text;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;
import components.app_shell;

const MAX_ITEMS: i64 = 32;
const MAX_SCOPES: i64 = 6;
const MAX_EVENTS: i64 = 16;

// Verified rosette badge & brand mark SVG paths from reference spec (`integrations.rs:30-66`).
const ICON_VERIFIED_BADGE: const u8[:] = "<path d=\"M18.9905 19H19M18.9905 19C18.3678 19.6175 17.2393 19.4637 16.4479 19.4637C15.4765 19.4637 15.0087 19.6537 14.3154 20.347C13.7251 20.9374 12.9337 22 12 22C11.0663 22 10.2749 20.9374 9.68457 20.347C8.99128 19.6537 8.52349 19.4637 7.55206 19.4637C6.76068 19.4637 5.63218 19.6175 5.00949 19C4.38181 18.3776 4.53628 17.2444 4.53628 16.4479C4.53628 15.4414 4.31616 14.9786 3.59938 14.2618C2.53314 13.1956 2.00002 12.6624 2 12C2.00001 11.3375 2.53312 10.8044 3.59935 9.73817C4.2392 9.09832 4.53628 8.46428 4.53628 7.55206C4.53628 6.76065 4.38249 5.63214 5 5.00944C5.62243 4.38178 6.7556 4.53626 7.55208 4.53626C8.46427 4.53626 9.09832 4.2392 9.73815 3.59937C10.8044 2.53312 11.3375 2 12 2C12.6625 2 13.1956 2.53312 14.2618 3.59937C14.9015 4.23907 15.5355 4.53626 16.4479 4.53626C17.2393 4.53626 18.3679 4.38247 18.9906 5C19.6182 5.62243 19.4637 6.75559 19.4637 7.55206C19.4637 8.55858 19.6839 9.02137 20.4006 9.73817C21.4669 10.8044 22 11.3375 22 12C22 12.6624 21.4669 13.1956 20.4006 14.2618C19.6838 14.9786 19.4637 15.4414 19.4637 16.4479C19.4637 17.2444 19.6182 18.3776 18.9905 19Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M9 12.8929C9 12.8929 10.2 13.5447 10.8 14.5C10.8 14.5 12.6 10.75 15 9.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const MARK_NOTION: const u8[:] = "<path fill=\"currentColor\" d=\"M4.459 4.208c.746.606 1.026.56 2.428.466l13.215-.793c.28 0 .047-.28-.046-.326L17.86 1.968c-.42-.326-.981-.7-2.055-.607L3.01 2.295c-.466.046-.56.28-.374.466zm.793 3.08v13.904c0 .747.373 1.027 1.214.98l14.523-.84c.841-.046.935-.56.935-1.167V6.354c0-.606-.233-.933-.748-.887l-15.177.887c-.56.047-.747.327-.747.933zm14.337.745c.093.42 0 .84-.42.888l-.7.14v10.264c-.608.327-1.168.514-1.635.514-.748 0-.935-.234-1.495-.933l-4.577-7.186v6.952L12.21 19s0 .84-1.168.84l-3.222.186c-.093-.186 0-.653.327-.746l.84-.233V9.854L7.822 9.76c-.094-.42.14-1.026.793-1.073l3.456-.233 4.764 7.279v-6.44l-1.215-.139c-.093-.514.28-.887.747-.933zM1.936 1.035l13.31-.98c1.634-.14 2.055-.047 3.082.7l4.249 2.986c.7.513.934.653.934 1.213v16.378c0 1.026-.373 1.634-1.68 1.726l-15.458.934c-.98.047-1.448-.093-1.962-.747l-3.129-4.06c-.56-.747-.793-1.306-.793-1.96V2.667c0-.839.374-1.54 1.447-1.632z\"></path>";
const MARK_LINEAR: const u8[:] = "<path fill=\"currentColor\" d=\"M2.886 4.18A11.982 11.982 0 0 1 11.99 0C18.624 0 24 5.376 24 12.009c0 3.64-1.62 6.903-4.18 9.105L2.887 4.18ZM1.817 5.626l16.556 16.556c-.524.33-1.075.62-1.65.866L.951 7.277c.247-.575.537-1.126.866-1.65ZM.322 9.163l14.515 14.515c-.71.172-1.443.282-2.195.322L0 11.358a12 12 0 0 1 .322-2.195Zm-.17 4.862 9.823 9.824a12.02 12.02 0 0 1-9.824-9.824Z\"></path>";
const MARK_FIGMA_COLOR: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 38 57\"><path d=\"M19 28.5a9.5 9.5 0 1 1 19 0 9.5 9.5 0 0 1-19 0Z\" fill=\"#1ABCFE\"></path><path d=\"M0 47.5A9.5 9.5 0 0 1 9.5 38H19v9.5a9.5 9.5 0 1 1-19 0Z\" fill=\"#0ACF83\"></path><path d=\"M19 0v19h9.5a9.5 9.5 0 1 0 0-19H19Z\" fill=\"#FF7262\"></path><path d=\"M0 9.5A9.5 9.5 0 0 0 9.5 19H19V0H9.5A9.5 9.5 0 0 0 0 9.5Z\" fill=\"#F24E1E\"></path><path d=\"M0 28.5A9.5 9.5 0 0 0 9.5 38H19V19H9.5A9.5 9.5 0 0 0 0 28.5Z\" fill=\"#A259FF\"></path></svg>";
const MARK_GITHUB: const u8[:] = "<path fill=\"currentColor\" d=\"M12 .297c-6.63 0-12 5.373-12 12 0 5.303 3.438 9.8 8.205 11.385.6.113.82-.258.82-.577 0-.285-.01-1.04-.015-2.04-3.338.724-4.042-1.61-4.042-1.61C4.422 18.07 3.633 17.7 3.633 17.7c-1.087-.744.084-.729.084-.729 1.205.084 1.838 1.236 1.838 1.236 1.07 1.835 2.809 1.305 3.495.998.108-.776.417-1.305.76-1.605-2.665-.3-5.466-1.332-5.466-5.93 0-1.31.465-2.38 1.235-3.22-.135-.303-.54-1.523.105-3.176 0 0 1.005-.322 3.3 1.23.96-.267 1.98-.399 3-.405 1.02.006 2.04.138 3 .405 2.28-1.552 3.285-1.23 3.285-1.23.645 1.653.24 2.873.12 3.176.765.84 1.23 1.91 1.23 3.22 0 4.61-2.805 5.625-5.475 5.92.42.36.81 1.096.81 2.22 0 1.606-.015 2.896-.015 3.286 0 .315.21.69.825.57C20.565 22.092 24 17.592 24 12.297c0-6.627-5.373-12-12-12\"></path>";
const MARK_HUBSPOT: const u8[:] = "<path fill=\"currentColor\" d=\"M18.164 7.93V5.084a2.198 2.198 0 001.267-1.978v-.067A2.2 2.2 0 0017.238.845h-.067a2.2 2.2 0 00-2.193 2.193v.067a2.196 2.196 0 001.252 1.973l.013.006v2.852a6.22 6.22 0 00-2.969 1.31l.012-.01-7.828-6.095A2.497 2.497 0 104.3 4.656l-.012.006 7.697 5.991a6.176 6.176 0 00-1.038 3.446c0 1.343.425 2.588 1.147 3.607l-.013-.02-2.342 2.343a1.968 1.968 0 00-.58-.095h-.002a2.033 2.033 0 102.033 2.033 1.978 1.978 0 00-.1-.595l.005.014 2.317-2.317a6.247 6.247 0 104.782-11.134l-.036-.005zm-.964 9.378a3.206 3.206 0 113.215-3.207v.002a3.206 3.206 0 01-3.207 3.207z\"></path>";
const MARK_STRIPE: const u8[:] = "<path fill=\"currentColor\" d=\"M13.976 9.15c-2.172-.806-3.356-1.426-3.356-2.409 0-.831.683-1.305 1.901-1.305 2.227 0 4.515.858 6.09 1.631l.89-5.494C18.252.975 15.697 0 12.165 0 9.667 0 7.589.654 6.104 1.872 4.56 3.147 3.757 4.992 3.757 7.218c0 4.039 2.467 5.76 6.476 7.219 2.585.92 3.445 1.574 3.445 2.583 0 .98-.84 1.545-2.354 1.545-1.875 0-4.965-.921-6.99-2.109l-.9 5.555C5.175 22.99 8.385 24 11.714 24c2.641 0 4.843-.624 6.328-1.813 1.664-1.305 2.525-3.236 2.525-5.732 0-4.128-2.524-5.851-6.594-7.305h.003z\"></path>";
const MARK_ZAPIER: const u8[:] = "<path fill=\"currentColor\" d=\"M18.5 10.75H14.56l2.79-2.79-1.77-1.77-2.79 2.79V4.99h-2.5v3.99L7.5 6.19 5.73 7.96l2.79 2.79H4.53v2.5h3.99l-2.79 2.79 1.77 1.77 2.79-2.79v3.99h2.5v-3.99l2.79 2.79 1.77-1.77-2.79-2.79h3.94v-2.5Z\"></path>";
const MARK_AIRTABLE: const u8[:] = "<path fill=\"currentColor\" d=\"M11.992 1.966c-.434 0-.87.086-1.28.257L1.779 5.917c-.503.208-.49.908.012 1.116l8.982 3.558a3.266 3.266 0 0 0 2.454 0l8.982-3.558c.503-.196.503-.908.012-1.116l-8.957-3.694a3.255 3.255 0 0 0-1.272-.257zM23.4 8.056a.589.589 0 0 0-.222.045l-10.012 3.877a.612.612 0 0 0-.38.564v8.896a.6.6 0 0 0 .821.552L23.62 18.1a.583.583 0 0 0 .38-.551V8.653a.6.6 0 0 0-.6-.596zM.676 8.095a.644.644 0 0 0-.48.19C.086 8.396 0 8.53 0 8.69v8.355c0 .442.515.737.908.54l6.27-3.006.307-.147 2.969-1.436c.466-.22.43-.908-.061-1.092L.883 8.138a.57.57 0 0 0-.207-.044z\"></path>";
const MARK_GOOGLE_ANALYTICS: const u8[:] = "<path fill=\"currentColor\" d=\"M22.84 2.9982v17.9987c.0086 1.6473-1.3197 2.9897-2.967 2.9984a2.9808 2.9808 0 01-.3677-.0208c-1.528-.226-2.6477-1.5558-2.6105-3.1V3.1204c-.0369-1.5458 1.0856-2.8762 2.6157-3.1 1.6361-.1915 3.1178.9796 3.3093 2.6158.014.1201.0208.241.0202.3619zM4.1326 18.0548c-1.6417 0-2.9726 1.331-2.9726 2.9726C1.16 22.6691 2.4909 24 4.1326 24s2.9726-1.3309 2.9726-2.9726-1.331-2.9726-2.9726-2.9726zm7.8728-9.0098c-.0171 0-.0342 0-.0513.0003-1.6495.0904-2.9293 1.474-2.891 3.1256v7.9846c0 2.167.9535 3.4825 2.3505 3.763 1.6118.3266 3.1832-.7152 3.5098-2.327.04-.1974.06-.3983.0593-.5998v-8.9585c.003-1.6474-1.33-2.9852-2.9773-2.9882z\"></path>";
const MARK_ZOOM: const u8[:] = "<path fill=\"currentColor\" d=\"M5.033 14.649H.743a.74.74 0 0 1-.686-.458.74.74 0 0 1 .16-.808L3.19 10.41H1.06A1.06 1.06 0 0 1 0 9.35h3.957c.301 0 .57.18.686.458a.74.74 0 0 1-.161.808L1.51 13.59h2.464c.585 0 1.06.475 1.06 1.06zM24 11.338c0-1.14-.927-2.066-2.066-2.066-.61 0-1.158.265-1.537.686a2.061 2.061 0 0 0-1.536-.686c-1.14 0-2.066.926-2.066 2.066v3.311a1.06 1.06 0 0 0 1.06-1.06v-2.251a1.004 1.004 0 0 1 2.013 0v2.251c0 .586.474 1.06 1.06 1.06v-3.311a1.004 1.004 0 0 1 2.012 0v2.251c0 .586.475 1.06 1.06 1.06zM16.265 12a2.728 2.728 0 1 1-5.457 0 2.728 2.728 0 0 1 5.457 0zm-1.06 0a1.669 1.669 0 1 0-3.338 0 1.669 1.669 0 0 0 3.338 0zm-4.82 0a2.728 2.728 0 1 1-5.458 0 2.728 2.728 0 0 1 5.457 0zm-1.06 0a1.669 1.669 0 1 0-3.338 0 1.669 1.669 0 0 0 3.338 0z\"></path>";
const MARK_DISCORD: const u8[:] = "<path fill=\"currentColor\" d=\"M20.317 4.3698a19.7913 19.7913 0 00-4.8851-1.5152.0741.0741 0 00-.0785.0371c-.211.3753-.4447.8648-.6083 1.2495-1.8447-.2762-3.68-.2762-5.4868 0-.1636-.3933-.4058-.8742-.6177-1.2495a.077.077 0 00-.0785-.037 19.7363 19.7363 0 00-4.8852 1.515.0699.0699 0 00-.0321.0277C.5334 9.0458-.319 13.5799.0992 18.0578a.0824.0824 0 00.0312.0561c2.0528 1.5076 4.0413 2.4228 5.9929 3.0294a.0777.0777 0 00.0842-.0276c.4616-.6304.8731-1.2952 1.226-1.9942a.076.076 0 00-.0416-.1057c-.6528-.2476-1.2743-.5495-1.8722-.8923a.077.077 0 01-.0076-.1277c.1258-.0943.2517-.1923.3718-.2914a.0743.0743 0 01.0776-.0105c3.9278 1.7933 8.18 1.7933 12.0614 0a.0739.0739 0 01.0785.0095c.1202.099.246.1981.3728.2924a.077.077 0 01-.0066.1276 12.2986 12.2986 0 01-1.873.8914.0766.0766 0 00-.0407.1067c.3604.698.7719 1.3628 1.225 1.9932a.076.076 0 00.0842.0286c1.961-.6067 3.9495-1.5219 6.0023-3.0294a.077.077 0 00.0313-.0552c.5004-5.177-.8382-9.6739-3.5485-13.6604a.061.061 0 00-.0312-.0286zM8.02 15.3312c-1.1825 0-2.1569-1.0857-2.1569-2.419 0-1.3332.9555-2.4189 2.157-2.4189 1.2108 0 2.1757 1.0952 2.1568 2.419 0 1.3332-.9555 2.4189-2.1569 2.4189zm7.9748 0c-1.1825 0-2.1569-1.0857-2.1569-2.419 0-1.3332.9554-2.4189 2.1569-2.4189 1.2108 0 2.1757 1.0952 2.1568 2.419 0 1.3332-.946 2.4189-2.1568 2.4189Z\"></path>";
const MARK_INTERCOM: const u8[:] = "<path fill=\"currentColor\" d=\"M21 0H3C1.343 0 0 1.343 0 3v18c0 1.658 1.343 3 3 3h18c1.658 0 3-1.342 3-3V3c0-1.657-1.342-3-3-3zm-5.801 4.399c0-.44.36-.8.802-.8.44 0 .8.36.8.8v10.688c0 .442-.36.801-.8.801-.443 0-.802-.359-.802-.801V4.399zM11.2 3.994c0-.44.357-.799.8-.799s.8.359.8.799v11.602c0 .44-.357.8-.8.8s-.8-.36-.8-.8V3.994zm-4 .405c0-.44.359-.8.799-.8.443 0 .802.36.802.8v10.688c0 .442-.36.801-.802.801-.44 0-.799-.359-.799-.801V4.399zM3.199 6c0-.442.36-.8.802-.8.44 0 .799.358.799.8v7.195c0 .441-.359.8-.799.8-.443 0-.802-.36-.802-.8V6zM20.52 18.202c-.123.105-3.086 2.593-8.52 2.593-5.433 0-8.397-2.486-8.521-2.593-.335-.288-.375-.792-.086-1.128.285-.334.79-.375 1.125-.09.047.041 2.693 2.211 7.481 2.211 4.848 0 7.456-2.186 7.479-2.207.334-.289.839-.25 1.128.086.289.336.25.84-.086 1.128zm.281-5.007c0 .441-.36.8-.801.8-.441 0-.801-.36-.801-.8V6c0-.442.361-.8.801-.8.441 0 .801.357.801.8v7.195z\"></path>";
const MARK_CALENDLY: const u8[:] = "<path fill=\"currentColor\" d=\"M19.655 14.262c.281 0 .557.023.828.064 0 .005-.005.01-.005.014-.105.267-.234.534-.381.786l-1.219 2.106c-1.112 1.936-3.177 3.127-5.411 3.127h-2.432c-2.23 0-4.294-1.191-5.412-3.127l-1.218-2.106a6.251 6.251 0 0 1 0-6.252l1.218-2.106C6.736 4.832 8.8 3.641 11.035 3.641h2.432c2.23 0 4.294 1.191 5.411 3.127l1.219 2.106c.147.252.271.519.381.786 0 .004.005.009.005.014-.267.041-.543.064-.828.064-1.816 0-2.501-.607-3.291-1.306-.764-.676-1.711-1.517-3.44-1.517h-1.029c-1.251 0-2.387.455-3.2 1.278-.796.805-1.233 1.904-1.233 3.099v1.411c0 1.196.437 2.295 1.233 3.099.813.823 1.949 1.278 3.2 1.278h1.034c1.729 0 2.676-.841 3.439-1.517.791-.703 1.471-1.306 3.287-1.301Z\"></path>";
const MARK_TYPEFORM: const u8[:] = "<path fill=\"currentColor\" d=\"M3.2 7.5H0v1.8h2.2v7.2h2V9.3h2.2V7.5H3.2zm14.6 1.9c-2.3 0-3.9 1.6-3.9 3.8s1.6 3.8 3.9 3.8 3.9-1.6 3.9-3.8-1.6-3.8-3.9-3.8zm0 5.9c-1.2 0-2-.9-2-2.1s.8-2.1 2-2.1 2 .9 2 2.1-.8 2.1-2 2.1zm-8.3-5.9c-2.2 0-3.7 1.6-3.7 3.8s1.5 3.8 3.8 3.8c1.5 0 2.7-.7 3.3-1.8l-1.6-.9c-.3.6-.9 1-1.7 1-1 0-1.8-.6-1.9-1.6h5.3v-.6c0-2.2-1.4-3.7-3.5-3.7zm-1.8 3c.2-.9.8-1.4 1.8-1.4.9 0 1.6.5 1.7 1.4H7.7z\"></path>";
const MARK_DROPBOX: const u8[:] = "<path fill=\"currentColor\" d=\"M6 1.807L0 5.629l6 3.822 6.001-3.822L6 1.807zM18 1.807l-6 3.822 6 3.822 6-3.822-6-3.822zM0 13.274l6 3.822 6.001-3.822L6 9.452l-6 3.822zM18 9.452l-6 3.822 6 3.822 6-3.822-6-3.822zM6 18.371l6.001 3.822 6-3.822-6-3.822L6 18.371z\"></path>";
const MARK_MIXPANEL: const u8[:] = "<path fill=\"currentColor\" d=\"M6.967 9.996h3.053c-.763-.477-1.048-1.145-1.431-2.384L7.443 3.366C6.919 1.458 6.49.551 4.39.551H.004v1.145h.621c1.286 0 1.431.477 1.814 1.908L3.44 7.326c.524 1.814 1.337 2.67 3.53 2.67h-.003Zm7.06 0h3.053c2.194 0 2.956-.86 3.484-2.67l1.001-3.722c.382-1.431.57-1.908 1.814-1.908H24V.551h-4.34c-2.146 0-2.576.86-3.053 2.815l-1.145 4.246c-.384 1.286-.673 1.907-1.435 2.384Zm-4.007 4.008h4.007V9.996H10.02v4.008ZM0 23.449h4.39c2.1 0 2.529-.907 3.053-2.815l1.146-4.246c.383-1.239.668-1.907 1.431-2.384H6.967c-2.194 0-3.007.86-3.531 2.67l-1.001 3.722c-.383 1.431-.524 1.907-1.814 1.907H0v1.146Zm19.65 0h4.343v-1.146h-.622c-1.239 0-1.431-.476-1.814-1.907l-1.001-3.722c-.524-1.814-1.286-2.67-3.483-2.67h-3.046c.762.477 1.041 1.098 1.424 2.384l1.145 4.246c.477 1.955.907 2.815 3.054 2.815Z\"></path>";
const MARK_MAKE: const u8[:] = "<path fill=\"currentColor\" d=\"M13.38 3.498c-.27 0-.511.19-.566.465L9.85 18.986a.578.578 0 0 0 .453.678l4.095.826a.58.58 0 0 0 .682-.455l2.963-15.021a.578.578 0 0 0-.453-.678l-4.096-.826a.589.589 0 0 0-.113-.012zm-5.876.098a.576.576 0 0 0-.516.318L.062 17.697a.575.575 0 0 0 .256.774l3.733 1.877a.578.578 0 0 0 .775-.258l6.926-13.781a.577.577 0 0 0-.256-.776L7.762 3.658a.571.571 0 0 0-.258-.062zm11.74.115a.576.576 0 0 0-.576.576v15.426c0 .318.258.578.576.578h4.178a.58.58 0 0 0 .578-.578V4.287a.578.578 0 0 0-.578-.576Z\"></path>";
const MARK_MIRO: const u8[:] = "<path fill=\"currentColor\" d=\"M17.392 3H14.55l2.63 4.8L11.79 3H8.95l2.68 5.6L6.2 3H3.35l2.89 7.2L3.35 21h2.85l5.43-10.2L8.95 21h2.84l5.39-11.2L14.55 21h2.84L21 9.4 17.392 3Z\"></path>";

// --- Key & Buffer Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn tab_eid(base: u64, f: IntegrationFilter) -> u64 {
    key(base, str("tab-", filter_as_id(f)))
}

fn row_eid(base: u64, item_id: const u8[:]) -> u64 {
    key(base, str("row-", item_id))
}

fn conn_eid(base: u64, item_id: const u8[:]) -> u64 {
    key(base, str("conn-", item_id))
}

fn insp_switch_eid(id_str: const u8[:], item_id: const u8[:]) -> u64 {
    kui_ui::eid_hash(str(id_str, "-insp-sw-", item_id))
}

fn scope_switch_eid(id_str: const u8[:], item_id: const u8[:], si: i64) -> u64 {
    kui_ui::eid_hash(str(id_str, "-scope-sw-", item_id, "-", si))
}

fn utf8_clip(s: const u8[:], cap: i64) -> i64 {
    var n = min(s.len, cap);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf48(s: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_clip(s, 48);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf64(s: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = utf8_clip(s, 64);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf96(s: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    let n = utf8_clip(s, 96);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf128(s: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(s, 128);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn is_ws_cp(cp: u32) -> bool {
    cp == ' ' || cp == '\t' || cp == '\n' || cp == '\r'
        || cp == 0x0B || cp == 0x0C || cp == 0x00A0
        || cp == 0x1680 || (cp >= 0x2000 && cp <= 0x200A)
        || cp == 0x2028 || cp == 0x2029 || cp == 0x202F
        || cp == 0x205F || cp == 0x3000
}

fn trim_slice(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    while lo < s.len {
        let cp, nxt = kui_ui::utf8_next(s, lo);
        if !is_ws_cp(cp) { break; }
        if nxt <= lo { lo += 1; } else { lo = nxt; }
    }
    var hi: i64 = s.len;
    while hi > lo {
        var prev = hi - 1;
        while prev > lo && (s[prev] & 0xc0) == 0x80 { prev -= 1; }
        let cp, _ = kui_ui::utf8_next(s, prev);
        if !is_ws_cp(cp) { break; }
        hi = prev;
    }
    s[lo..hi]
}

fn eq_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        var ca = a[i];
        var cb = b[i];
        if ca >= 'A' && ca <= 'Z' { ca += 32; }
        if cb >= 'A' && cb <= 'Z' { cb += 32; }
        if ca != cb { return false; }
    }
    true
}

// --- Public Data Model & Events (1:1 Rust Parity) ---

enum IntegrationFilter {
    All,
    Connected,
    Available,
}

fn all_filters() -> IntegrationFilter[3] {
    [IntegrationFilter.All, IntegrationFilter.Connected, IntegrationFilter.Available]
}

fn filter_from_i64(v: i64) -> IntegrationFilter {
    if v == 1 { return IntegrationFilter.Connected; }
    if v == 2 { return IntegrationFilter.Available; }
    IntegrationFilter.All
}

fn filter_to_i64(f: IntegrationFilter) -> i64 {
    match f {
        All => 0,
        Connected => 1,
        Available => 2,
    }
}

fn filter_as_id(f: IntegrationFilter) -> const u8[:] {
    match f {
        All => "all",
        Connected => "connected",
        Available => "available",
    }
}

fn filter_label(ui: const kui_ui::Ui&, f: IntegrationFilter) -> const u8[:] {
    match f {
        All => kui::tr(ui, "All", "全部"),
        Connected => kui::tr(ui, "Connected", "已连接"),
        Available => kui::tr(ui, "Available", "可连接"),
    }
}

enum IntegrationCategory {
    Popular,
    Google,
    Communication,
}

fn all_categories() -> IntegrationCategory[3] {
    [IntegrationCategory.Popular, IntegrationCategory.Google, IntegrationCategory.Communication]
}

fn cat_from_i64(v: i64) -> IntegrationCategory {
    if v == 1 { return IntegrationCategory.Google; }
    if v == 2 { return IntegrationCategory.Communication; }
    IntegrationCategory.Popular
}

fn cat_to_i64(c: IntegrationCategory) -> i64 {
    match c {
        Popular => 0,
        Google => 1,
        Communication => 2,
    }
}

fn cat_as_id(c: IntegrationCategory) -> const u8[:] {
    match c {
        Popular => "popular",
        Google => "google",
        Communication => "communication",
    }
}

fn cat_title(ui: const kui_ui::Ui&, c: IntegrationCategory) -> const u8[:] {
    match c {
        Popular => kui::tr(ui, "Popular", "常用推荐"),
        Google => "Google",
        Communication => kui::tr(ui, "Communication", "沟通与表单"),
    }
}

struct IntegrationScope {
    key: u8[..48] = [],
    description: u8[..96] = [],
    enabled: bool = true,
}

fn scope_new(scope_key: const u8[:], description: const u8[:], enabled: bool = true) -> IntegrationScope {
    IntegrationScope {
        key: buf48(scope_key),
        description: buf96(description),
        enabled: enabled,
    }
}

struct IntegrationItem {
    id: u8[..48] = [],
    name: u8[..48] = [],
    description: u8[..128] = [],
    category: IntegrationCategory = IntegrationCategory.Popular,
    verified: bool = false,
    connected: bool = false,
    collapsed_by_default: bool = false,
    account: u8[..64] = [],
    sync_status: u8[..64] = [],
    scopes: IntegrationScope[..6] = [],
}

fn item_new(
    id: const u8[:],
    name: const u8[:],
    description: const u8[:],
    category: IntegrationCategory,
) -> IntegrationItem {
    var sc: IntegrationScope[..6] = [];
    sc.push(scope_new("records:read", str("Read linked ", name, " items and metadata in chat")));
    sc.push(scope_new("records:write", str("Create and update ", name, " actions from threads")));
    sc.push(scope_new("webhooks:receive", str("Deliver live ", name, " activity events")));
    IntegrationItem {
        id: buf48(id),
        name: buf48(name),
        description: buf128(description),
        category: category,
        verified: false,
        connected: false,
        collapsed_by_default: false,
        account: buf64("alex@acme.ai"),
        sync_status: buf64("Synced 2m ago · Webhook 99.98%"),
        scopes: sc,
    }
}

fn with_verified(it: IntegrationItem, verified: bool) -> IntegrationItem {
    var out = it;
    out.verified = verified;
    out
}

fn with_connected(it: IntegrationItem, connected: bool) -> IntegrationItem {
    var out = it;
    out.connected = connected;
    out
}

fn with_collapsed(it: IntegrationItem, collapsed: bool) -> IntegrationItem {
    var out = it;
    out.collapsed_by_default = collapsed;
    out
}

fn with_account(it: IntegrationItem, account: const u8[:]) -> IntegrationItem {
    var out = it;
    out.account = buf64(account);
    out
}

fn with_sync_status(it: IntegrationItem, sync_status: const u8[:]) -> IntegrationItem {
    var out = it;
    out.sync_status = buf64(sync_status);
    out
}

fn with_scopes(it: IntegrationItem, scopes: const IntegrationScope[:]) -> IntegrationItem {
    var out = it;
    out.scopes.resize(0);
    for i in 0..min(scopes.len, MAX_SCOPES) {
        out.scopes.push(scopes[i]);
    }
    out
}

// All 7 upstream event variants (`integrations.rs:228-243`).
enum IntegrationsEvent {
    Navigate { label: u8[..64] },
    FilterChanged { filter: IntegrationFilter },
    ConnectionToggled { id: u8[..48], connected: bool },
    Selected { id: u8[..48] },
    ScopeToggled { id: u8[..48], scope: u8[..48], enabled: bool },
    IntegrationRequested { request: u8[..128] },
    WebhookTested { id: u8[..48] },
}

// --- Default 22 Integrations & Pure Query/Summary Helpers ---

fn default_integrations() -> IntegrationItem[..32] {
    var out: IntegrationItem[..32] = [];

    // Popular (6 visible + 4 collapsed)
    let slack_scopes: IntegrationScope[3] = [
        scope_new("channels:read", "List public and shared workspace channels"),
        scope_new("chat:write", "Post interactive alerts and thread replies"),
        scope_new("commands", "Run slash actions directly from channels"),
    ];
    out.push(
        item_new(
            "slack",
            "Slack",
            "Get alerts in your channels and act on them without leaving the conversation.",
            IntegrationCategory.Popular,
        )
        .with_verified(true)
        .with_connected(true)
        .with_scopes(slack_scopes)
    );
    out.push(
        item_new(
            "notion",
            "Notion",
            "Turn records into pages and keep project docs in sync both ways.",
            IntegrationCategory.Popular,
        )
        .with_verified(true)
    );
    out.push(
        item_new(
            "linear",
            "Linear",
            "Create issues from customer feedback and track them to release.",
            IntegrationCategory.Popular,
        )
        .with_verified(true)
    );
    out.push(
        item_new(
            "figma",
            "Figma",
            "Preview designs inline and link frames to the work they belong to.",
            IntegrationCategory.Popular,
        )
        .with_verified(true)
    );
    out.push(
        item_new(
            "github",
            "GitHub",
            "Link pull requests and see deploy status next to every task.",
            IntegrationCategory.Popular,
        )
        .with_verified(true)
    );
    out.push(
        item_new(
            "hubspot",
            "HubSpot",
            "Keep contacts, companies and deals matched across both tools.",
            IntegrationCategory.Popular,
        )
        .with_verified(true)
    );
    out.push(
        item_new(
            "stripe",
            "Stripe",
            "Sync subscriptions, invoices and customer billing status automatically.",
            IntegrationCategory.Popular,
        )
        .with_verified(true)
        .with_collapsed(true)
    );
    out.push(
        item_new(
            "zapier",
            "Zapier",
            "Trigger automated workflows across thousands of apps on any update.",
            IntegrationCategory.Popular,
        )
        .with_verified(true)
        .with_collapsed(true)
    );
    out.push(
        item_new(
            "airtable",
            "Airtable",
            "Mirror structured bases and views into your workspace records.",
            IntegrationCategory.Popular,
        )
        .with_collapsed(true)
    );
    out.push(
        item_new(
            "jira",
            "Jira",
            "Link engineering epics and sprint issues to customer feedback.",
            IntegrationCategory.Popular,
        )
        .with_verified(true)
        .with_collapsed(true)
    );

    // Google (3 visible)
    out.push(item_new(
        "google-drive",
        "Google Drive",
        "Pick files from Drive and preview them without downloading.",
        IntegrationCategory.Google,
    ));
    out.push(item_new(
        "google-calendar",
        "Google Calendar",
        "See upcoming meetings with every contact in one timeline.",
        IntegrationCategory.Google,
    ));
    out.push(item_new(
        "google-analytics",
        "Google Analytics",
        "Attribute signups to the campaigns and pages that brought them.",
        IntegrationCategory.Google,
    ));

    // Communication (6 visible + 3 collapsed)
    out.push(item_new(
        "zoom",
        "Zoom",
        "Start meetings from any record and save the recording link.",
        IntegrationCategory.Communication,
    ));
    out.push(item_new(
        "discord",
        "Discord",
        "Post updates to community channels when something ships.",
        IntegrationCategory.Communication,
    ));
    out.push(item_new(
        "intercom",
        "Intercom",
        "See conversations next to the customer and reply from one place.",
        IntegrationCategory.Communication,
    ));
    out.push(item_new(
        "calendly",
        "Calendly",
        "Log booked meetings and the answers people gave when booking.",
        IntegrationCategory.Communication,
    ));
    out.push(item_new(
        "typeform",
        "Typeform",
        "Create records from form answers the moment they come in.",
        IntegrationCategory.Communication,
    ));
    out.push(item_new(
        "dropbox",
        "Dropbox",
        "Attach files from Dropbox and keep shared folders linked.",
        IntegrationCategory.Communication,
    ));
    out.push(
        item_new(
            "mixpanel",
            "Mixpanel",
            "Chart product cohorts and funnel conversion next to accounts.",
            IntegrationCategory.Communication,
        )
        .with_collapsed(true)
    );
    out.push(
        item_new(
            "make",
            "Make",
            "Build multi-step webhook scenarios with visual branching.",
            IntegrationCategory.Communication,
        )
        .with_collapsed(true)
    );
    out.push(
        item_new(
            "miro",
            "Miro",
            "Embed collaborative boards and workshop canvases inline.",
            IntegrationCategory.Communication,
        )
        .with_collapsed(true)
    );

    out
}

fn filter_integrations(
    items: const IntegrationItem[:],
    filter: IntegrationFilter,
    query: const u8[:],
) -> i64[..32] {
    var out: i64[..32] = [];
    let q = trim_slice(query);
    for idx in 0..min(items.len, MAX_ITEMS) {
        let item = items[idx];
        let status_ok = match filter {
            All => true,
            Connected => item.connected,
            Available => !item.connected,
        };
        let query_ok = q.len == 0
            || kui::contains_ci(item.name, q)
            || kui::contains_ci(item.description, q)
            || kui::contains_ci(cat_as_id(item.category), q);
        if status_ok && query_ok {
            out.push(idx);
        }
    }
    out
}

fn format_more_label(names: const (const u8[:])[:], more_word: const u8[:]) -> u8[..128] {
    if names.len == 0 {
        return buf128("");
    }
    if names.len == 1 {
        return buf128(names[0]);
    }
    if names.len == 2 {
        return buf128(str(names[0], " and ", names[1]));
    }
    buf128(str(names[0], ", ", names[1], " and ", names.len - 2, " ", more_word))
}

fn format_more_label_for_indices(
    items: const IntegrationItem[:],
    indices: const i64[:],
    more_word: const u8[:],
) -> u8[..128] {
    if indices.len == 0 {
        return buf128("");
    }
    if indices.len == 1 {
        return buf128(items[indices[0]].name);
    }
    if indices.len == 2 {
        return buf128(str(items[indices[0]].name, " and ", items[indices[1]].name));
    }
    buf128(str(items[indices[0]].name, ", ", items[indices[1]].name, " and ", indices.len - 2, " ", more_word))
}

// --- IntegrationsScreen State, Constructors, Builders & Accessors ---

struct IntegrationsScreen {
    id_str: const u8[:] = "integrations",
    shell: kui::AppShell = kui::AppShell {
        id_str: "integrations-shell",
        layout: kui::AppShellLayout.Inset,
        preset: kui::AppShellPreset.Chat,
        workspace_idx: 0,
        active_nav: 2,
        side_cards: true,
        has_work_area: false,
        panel_open: false,
        panel_width: 340.0,
        sidebar_width: 272.0,
        ..
    },
    workspace: u8[..48] = [],
    user_name: u8[..48] = [],
    user_email: u8[..64] = [],
    standalone: bool = false,
    loading: bool = false,
    empty: bool = false,
    filter: IntegrationFilter = IntegrationFilter.All,
    items: IntegrationItem[..32] = [],
    expanded_categories: bool[3] = [false, false, false],
    selected_id: u8[..48] = [],
    last_selected_id: u8[..48] = [],
    focused_idx: i64 = 0,
    request_open: bool = false,
    search_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Search, .. },
    request_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    editors_init: bool = false,
    toast_msg: u8[..128] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    page_width: f32 = 900.0,
    last_vp_w: f32 = 0.0,
    started_at: f64 = -1.0,
    events: IntegrationsEvent[..16] = [],
}

type State = IntegrationsScreen;

fn init_screen(s: IntegrationsScreen&, id: const u8[:] = "integrations") {
    let base = kui_ui::eid_hash(id);
    s.id_str = id;
    s.shell = kui::app_shell_new("integrations-shell", kui::AppShellLayout.Inset)
        .app_shell_with_preset(kui::AppShellPreset.Chat)
        .app_shell_with_active(2)
        .app_shell_with_side_cards(true)
        .app_shell_with_work_area(false, false)
        .app_shell_with_panel_width(340.0);
    s.workspace = buf48("Acme");
    s.user_name = buf48("Alex Morgan");
    s.user_email = buf64("alex@acme.ai");
    s.standalone = false;
    s.loading = false;
    s.empty = false;
    s.filter = IntegrationFilter.All;
    s.items = default_integrations();
    s.expanded_categories = [false, false, false];
    s.selected_id.resize(0);
    s.last_selected_id.resize(0);
    s.focused_idx = 0;
    s.request_open = false;
    s.search_ed = kui::Editor { id: key(base, "search-editor"), mode: kui::InputMode.Search, .. };
    s.request_ed = kui::Editor { id: key(base, "request-editor"), mode: kui::InputMode.Single, .. };
    s.editors_init = true;
    s.toast_msg.resize(0);
    s.toast_timer = kui::ProToastTimer {};
    s.page_width = 900.0;
    s.last_vp_w = 0.0;
    s.started_at = -1.0;
    s.events.resize(0);
}

fn new(id: const u8[:] = "integrations") -> IntegrationsScreen {
    var s = IntegrationsScreen {};
    init_screen(s, id);
    s
}

fn with_standalone(s: IntegrationsScreen, standalone: bool) -> IntegrationsScreen {
    var out = s;
    out.standalone = standalone;
    out
}

fn with_workspace(s: IntegrationsScreen, workspace: const u8[:]) -> IntegrationsScreen {
    var out = s;
    out.workspace = buf48(workspace);
    out.shell.workspace_idx = 0;
    out.shell.custom_workspace = "";
    out
}

fn with_user(s: IntegrationsScreen, name: const u8[:], email: const u8[:]) -> IntegrationsScreen {
    var out = s;
    out.user_name = buf48(name);
    out.user_email = buf64(email);
    out
}

fn with_loading(s: IntegrationsScreen, loading: bool) -> IntegrationsScreen {
    var out = s;
    out.loading = loading;
    out
}

fn with_empty(s: IntegrationsScreen, empty: bool) -> IntegrationsScreen {
    var out = s;
    out.empty = empty;
    out
}

fn with_filter(s: IntegrationsScreen, filter: IntegrationFilter) -> IntegrationsScreen {
    var out = s;
    out.filter = filter;
    out
}

fn with_items(s: IntegrationsScreen, items: const IntegrationItem[:]) -> IntegrationsScreen {
    var out = s;
    out.items.resize(0);
    for i in 0..min(items.len, MAX_ITEMS) {
        out.items.push(items[i]);
    }
    out
}

fn set_loading(s: IntegrationsScreen&, loading: bool) {
    s.loading = loading;
}

fn set_empty(s: IntegrationsScreen&, empty: bool) {
    s.empty = empty;
}

fn is_loading(s: const IntegrationsScreen&) -> bool {
    s.loading
}

fn is_empty(s: const IntegrationsScreen&) -> bool {
    s.empty
}

fn filter(s: const IntegrationsScreen&) -> IntegrationFilter {
    s.filter
}

fn items(s: const IntegrationsScreen&) -> const IntegrationItem[:] {
    s.items
}

fn shell(s: IntegrationsScreen&) -> kui::AppShell& {
    s.shell
}

fn events(s: const IntegrationsScreen&) -> const IntegrationsEvent[:] {
    s.events
}

fn clear_events(s: IntegrationsScreen&) {
    s.events.resize(0);
}

fn emit(s: IntegrationsScreen&, ev: IntegrationsEvent) {
    if s.events.len < MAX_EVENTS {
        s.events.push(ev);
    }
}

fn show_toast(s: IntegrationsScreen&, msg: const u8[:]) {
    s.toast_msg = buf128(msg);
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn find_item_idx(s: const IntegrationsScreen&, id: const u8[:]) -> i64 {
    if id.len == 0 { return -1; }
    for i in 0..s.items.len {
        if s.items[i].id == id {
            return i;
        }
    }
    -1
}

fn ensure_editors(s: IntegrationsScreen&, base: u64) {
    let sid = key(base, "search-editor");
    let rid = key(base, "request-editor");
    if !s.editors_init || s.search_ed.id != sid {
        s.search_ed.id = sid;
        s.search_ed.mode = kui::InputMode.Search;
    }
    if !s.editors_init || s.request_ed.id != rid {
        s.request_ed.id = rid;
        s.request_ed.mode = kui::InputMode.Single;
    }
    s.editors_init = true;
}

fn toggle_connection_idx(s: IntegrationsScreen&, idx: i64, ui: const kui_ui::Ui&) {
    if idx < 0 || idx >= s.items.len { return; }
    s.items[idx].connected = !s.items[idx].connected;
    let connected = s.items[idx].connected;
    let name = s.items[idx].name;
    let item_id = s.items[idx].id;
    let prefix = if connected {
        kui::tr(ui, "Connected", "已连接")
    } else {
        kui::tr(ui, "Disconnected", "已断开")
    };
    s.show_toast(str(prefix, " ", name));
    s.emit(IntegrationsEvent.ConnectionToggled { id: item_id, connected: connected });
}

fn select_integration_idx(s: IntegrationsScreen&, idx: i64) {
    if idx < 0 || idx >= s.items.len { return; }
    let item_id = s.items[idx].id;
    s.selected_id = item_id;
    s.last_selected_id = item_id;
    s.shell.panel_open = true;
    s.emit(IntegrationsEvent.Selected { id: item_id });
}

fn close_inspector(s: IntegrationsScreen&) {
    s.selected_id.resize(0);
    s.shell.panel_open = false;
}

fn submit_request(s: IntegrationsScreen&, ui: kui_ui::Ui&) -> bool {
    let val = buf128(trim_slice(s.request_ed.value));
    if val.len == 0 {
        return false;
    }
    kui::set_text(s.request_ed, "");
    s.request_open = false;
    if ui.is_focused(s.request_ed.id) {
        ui.clear_focus();
    }
    s.show_toast(str(kui::tr(ui, "Request submitted", "已提交申请"), ": ", val));
    s.emit(IntegrationsEvent.IntegrationRequested { request: val });
    true
}

// --- Brand Marks & Logos (`integrations.rs:247-407`) ---

fn solid_tile(
    ui: kui_ui::Ui&,
    side: f32,
    bg: kgpui::Hsla,
    mark: kui_ui::El,
    has_border: bool,
    border_c: kgpui::Hsla,
) -> kui_ui::El {
    let radius: f32 = if side <= 22.0 { 6.0 } else { 8.0 };
    var tile = kui_ui::div(ui)
        .size(side)
        .flex_none()
        .rounded(radius)
        .bg(bg)
        .flex_row()
        .items_center()
        .justify_center()
        .child(mark);
    if has_border {
        tile = tile.border_1().border_color(border_c);
    }
    tile
}

fn open_mark(ui: kui_ui::Ui&, side: f32, mark: kui_ui::El, p: kui::ProPalette) -> kui_ui::El {
    if side <= 22.0 {
        let bc = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { p.line };
        return solid_tile(ui, side, p.logo_tile, mark, true, bc);
    }
    kui_ui::div(ui)
        .size(side)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .child(mark)
}

fn render_integration_logo(
    ui: kui_ui::Ui&,
    id: const u8[:],
    name: const u8[:],
    side: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let k = trim_slice(id);
    let compact_tile = side <= 22.0;
    let glyph: f32 = if compact_tile { 12.0 } else { 18.0 };
    let bare_glyph: f32 = if compact_tile { 13.0 } else { 20.0 };
    let white = kui_ui::rgb(0xffffff);
    let no_bdr = kgpui::transparent_black();

    if eq_ci(k, "slack") {
        let art = kui::pro_app_artwork("slack");
        if art.len > 0 {
            return open_mark(ui, side, kui_ui::svg_el(ui, art, bare_glyph, 24.0, p.ink), p);
        }
        return kui::pro_app_tile(ui, "slack", side);
    }
    if eq_ci(k, "notion") {
        return open_mark(ui, side, kui::pro_svg(ui, MARK_NOTION, bare_glyph, 24.0, p.ink), p);
    }
    if eq_ci(k, "linear") {
        return solid_tile(ui, side, kui_ui::rgb(0x5e6ad2), kui::pro_svg(ui, MARK_LINEAR, glyph, 24.0, white), false, no_bdr);
    }
    if eq_ci(k, "figma") {
        return open_mark(ui, side, kui_ui::svg_el(ui, MARK_FIGMA_COLOR, bare_glyph, 57.0, white), p);
    }
    if eq_ci(k, "github") {
        return solid_tile(ui, side, kui_ui::rgb(0x1f2328), kui::pro_svg(ui, MARK_GITHUB, glyph, 24.0, white), p.dark, p.line_strong);
    }
    if eq_ci(k, "hubspot") {
        return open_mark(ui, side, kui::pro_svg(ui, MARK_HUBSPOT, bare_glyph, 24.0, kui_ui::rgb(0xff7a59)), p);
    }
    if eq_ci(k, "stripe") {
        return solid_tile(ui, side, kui_ui::rgb(0x635bff), kui::pro_svg(ui, MARK_STRIPE, glyph, 24.0, white), false, no_bdr);
    }
    if eq_ci(k, "zapier") {
        return solid_tile(ui, side, kui_ui::rgb(0xff4f00), kui::pro_svg(ui, MARK_ZAPIER, glyph, 24.0, white), false, no_bdr);
    }
    if eq_ci(k, "airtable") {
        return open_mark(ui, side, kui::pro_svg(ui, MARK_AIRTABLE, bare_glyph, 24.0, kui_ui::rgb(0x18bfff)), p);
    }
    if eq_ci(k, "google-drive") || eq_ci(k, "google drive") {
        let art = kui::pro_app_artwork("google drive");
        if art.len > 0 {
            return open_mark(ui, side, kui_ui::svg_el(ui, art, bare_glyph, 24.0, p.ink), p);
        }
        return kui::pro_app_tile(ui, "google drive", side);
    }
    if eq_ci(k, "google-calendar") || eq_ci(k, "google calendar") {
        let art = kui::pro_app_artwork("google calendar");
        if art.len > 0 {
            return open_mark(ui, side, kui_ui::svg_el(ui, art, bare_glyph, 24.0, p.ink), p);
        }
        return kui::pro_app_tile(ui, "google calendar", side);
    }
    if eq_ci(k, "google-analytics") || eq_ci(k, "google analytics") {
        return open_mark(ui, side, kui::pro_svg(ui, MARK_GOOGLE_ANALYTICS, bare_glyph, 24.0, kui_ui::rgb(0xe37400)), p);
    }
    if eq_ci(k, "zoom") {
        return solid_tile(ui, side, kui_ui::rgb(0x0b5cff), kui::pro_svg(ui, MARK_ZOOM, glyph, 24.0, white), false, no_bdr);
    }
    if eq_ci(k, "discord") {
        return solid_tile(ui, side, kui_ui::rgb(0x5865f2), kui::pro_svg(ui, MARK_DISCORD, glyph, 24.0, white), false, no_bdr);
    }
    if eq_ci(k, "intercom") {
        return solid_tile(ui, side, kui_ui::rgb(0x1f8ded), kui::pro_svg(ui, MARK_INTERCOM, glyph, 24.0, white), false, no_bdr);
    }
    if eq_ci(k, "calendly") {
        return solid_tile(ui, side, kui_ui::rgb(0x006bff), kui::pro_svg(ui, MARK_CALENDLY, glyph, 24.0, white), false, no_bdr);
    }
    if eq_ci(k, "typeform") {
        return solid_tile(ui, side, kui_ui::rgb(0x262627), kui::pro_svg(ui, MARK_TYPEFORM, glyph, 24.0, white), p.dark, p.line_strong);
    }
    if eq_ci(k, "dropbox") {
        return open_mark(ui, side, kui::pro_svg(ui, MARK_DROPBOX, bare_glyph, 24.0, kui_ui::rgb(0x0061ff)), p);
    }
    if eq_ci(k, "mixpanel") {
        return solid_tile(ui, side, kui_ui::rgb(0x7856ff), kui::pro_svg(ui, MARK_MIXPANEL, glyph, 24.0, white), false, no_bdr);
    }
    if eq_ci(k, "make") {
        return solid_tile(ui, side, kui_ui::rgb(0x6d00cc), kui::pro_svg(ui, MARK_MAKE, glyph, 24.0, white), false, no_bdr);
    }
    if eq_ci(k, "miro") {
        return solid_tile(ui, side, kui_ui::rgb(0xfddd35), kui::pro_svg(ui, MARK_MIRO, glyph, 24.0, kui_ui::rgb(0x171717)), false, no_bdr);
    }
    kui::pro_app_tile(ui, name, side)
}

// --- Shared Button Helper (exact ProBtnStyle tokens, decoupled from clicked check) ---

fn int_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    has_icon: bool,
    icon: kui::ProIcon,
    style_kind: kui::ProBtnStyle,
    small: bool,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let height_px: f32 = if small { 28.0 } else { 32.0 };
    let pad_x: f32 = if small { 9.0 } else { 12.0 };
    let fs: f32 = if small { 12.5 } else { 13.0 };
    let isz: f32 = if small { 13.0 } else { 14.0 };
    let bg_c = match style_kind {
        Primary => p.primary,
        Secondary => p.card,
        Ghost => kgpui::transparent_black(),
        Danger => p.red_soft,
        Subtle => p.subtle,
    };
    let hov_c = match style_kind {
        Primary => kui::pro_mix_color(p.primary, p.on_primary, 0.12),
        Secondary => p.chip_hover,
        Ghost => p.hover,
        Danger => p.red.opacity(0.22),
        Subtle => p.hover,
    };
    let fg_c = match style_kind {
        Primary => p.on_primary,
        Danger => p.red_ink,
        Ghost => p.text,
        _ => p.ink,
    };
    let bc = match style_kind {
        Primary => kgpui::transparent_black(),
        Ghost => kgpui::transparent_black(),
        Danger => p.red.opacity(0.28),
        _ => p.line_strong,
    };
    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(height_px)
        .px_pad(pad_x)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0)
        .rounded(7.0)
        .bg(bg_c)
        .hover_bg(hov_c)
        .cursor_pointer()
        .focus_ring(p.focus);
    if bc.a > 0.001 {
        btn = btn.border_1().border_color(bc);
    }
    if has_icon {
        btn = btn.child(kui::pro_icon(ui, icon, isz, fg_c));
    }
    btn.child(kui_ui::text_el(ui, label).text_size(fs).font_medium().text_color(fg_c).whitespace_nowrap())
}

// --- Frame Input Processing ---

fn is_row_eid(s: const IntegrationsScreen&, base: u64, eid: u64) -> bool {
    if eid == 0 { return false; }
    for i in 0..s.items.len {
        if row_eid(base, s.items[i].id) == eid {
            return true;
        }
    }
    false
}

fn update(s: IntegrationsScreen&, ui: kui_ui::Ui&, base: u64, shell_base: u64) {
    s.clear_events();
    s.ensure_editors(base);
    if s.started_at < 0.0 {
        s.started_at = kui_ui::now_secs();
    }

    // Sync workspace picker clicks from AppShell workspace switcher popover
    if !s.standalone {
        if ui.was_clicked(kui_ui::eid_index(shell_base, 220)) { s.workspace = buf48("Acme"); }
        else if ui.was_clicked(kui_ui::eid_index(shell_base, 221)) { s.workspace = buf48("Fieldwork"); }
        else if ui.was_clicked(kui_ui::eid_index(shell_base, 222)) { s.workspace = buf48("Northwind"); }
        if ui.was_clicked(kui_ui::eid_child(shell_base, "fold-panel")) {
            s.close_inspector();
            ui.request_animation_frame();
        }
    }

    let shell_overlay_open = !s.standalone && (
        s.shell.cmd_open
        || s.shell.ws_menu_open
        || s.shell.user_menu_open
        || s.shell.mobile_side_open
    );
    if shell_overlay_open {
        return;
    }

    // Track whether any editor was focused BEFORE processing this frame's events
    let search_focused = ui.is_focused(s.search_ed.id);
    let req_focused = ui.is_focused(s.request_ed.id);
    let any_editor_focused = search_focused || req_focused;

    // Search box click & clear-search button
    if ui.was_clicked(key(base, "clear-search")) {
        kui::set_text(s.search_ed, "");
        s.focused_idx = 0;
    } else if ui.was_clicked(key(base, "search-box")) {
        ui.set_focus(s.search_ed.id, false);
    }

    // Request popover open/close/scrim/input clicks
    if ui.was_clicked(key(base, "req-btn")) {
        s.request_open = !s.request_open;
        if s.request_open {
            ui.set_focus(s.request_ed.id, false);
        } else if ui.is_focused(s.request_ed.id) {
            ui.clear_focus();
        }
        ui.request_animation_frame();
        return;
    }
    if ui.was_clicked(key(base, "empty-req")) {
        s.request_open = true;
        ui.set_focus(s.request_ed.id, false);
        ui.request_animation_frame();
        return;
    }
    if s.request_open {
        if ui.was_clicked(key(base, "req-scrim")) || ui.was_clicked(key(base, "req-cancel")) {
            s.request_open = false;
            if ui.is_focused(s.request_ed.id) {
                ui.clear_focus();
            }
            ui.request_animation_frame();
            return;
        }
        if ui.was_clicked(key(base, "req-input-box")) {
            ui.set_focus(s.request_ed.id, false);
        }
        if ui.was_clicked(key(base, "req-submit")) {
            let _ = s.submit_request(ui);
            ui.request_animation_frame();
            return;
        }
    }

    // Persistent Editor input handling
    let search_ev = kui::edit_input(s.search_ed, ui);
    if search_ev == kui::EditEvent.Changed {
        s.focused_idx = 0;
    }

    if s.request_open {
        let req_ev = kui::edit_input(s.request_ed, ui);
        if req_ev == kui::EditEvent.Submitted {
            let _ = s.submit_request(ui);
            ui.request_animation_frame();
            return;
        }
        if req_ev == kui::EditEvent.Cancelled {
            s.request_open = false;
            if ui.is_focused(s.request_ed.id) {
                ui.clear_focus();
            }
            ui.request_animation_frame();
            return;
        }
        // Global Escape while request popover is open (even if input isn't focused)
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.KeyDown && ui.event_key_name(ev) == "Escape" {
                s.request_open = false;
                if ui.is_focused(s.request_ed.id) {
                    ui.clear_focus();
                }
                ui.request_animation_frame();
                return;
            }
        }
        return;
    }

    // Filter tabs (`All`, `Connected`, `Available`)
    let flts = all_filters();
    for fi in 0..3 {
        if ui.was_clicked(tab_eid(base, flts[fi])) {
            s.filter = flts[fi];
            s.focused_idx = 0;
            s.emit(IntegrationsEvent.FilterChanged { filter: flts[fi] });
            ui.request_animation_frame();
            return;
        }
    }

    // Empty-filter reset CTA ("Show all integrations")
    if ui.was_clicked(key(base, "clear-empty-flt")) {
        let prev = s.filter;
        s.filter = IntegrationFilter.All;
        kui::set_text(s.search_ed, "");
        s.focused_idx = 0;
        if prev != IntegrationFilter.All {
            s.emit(IntegrationsEvent.FilterChanged { filter: IntegrationFilter.All });
        }
        ui.request_animation_frame();
        return;
    }

    // Category overflow expand / collapse buttons
    let cats = all_categories();
    for ci in 0..3 {
        let cid = cat_as_id(cats[ci]);
        if ui.was_clicked(key(base, str("more-", cid))) {
            s.expanded_categories[ci] = true;
            ui.request_animation_frame();
            return;
        }
        if ui.was_clicked(key(base, str("less-", cid))) {
            s.expanded_categories[ci] = false;
            ui.request_animation_frame();
            return;
        }
    }

    // Inspector interactions (connection switch, webhook Ping, per-item scope switches, primary CTA)
    let sel_idx = s.find_item_idx(s.selected_id);
    if sel_idx >= 0 {
        let sel_item_id = s.items[sel_idx].id;
        if ui.was_clicked(insp_switch_eid(s.id_str, sel_item_id)) {
            s.toggle_connection_idx(sel_idx, ui);
            ui.request_animation_frame();
            return;
        }
        if ui.was_clicked(key(base, "insp-conn-action")) {
            s.toggle_connection_idx(sel_idx, ui);
            ui.request_animation_frame();
            return;
        }
        if ui.was_clicked(key(base, "test-webhook")) {
            s.show_toast(kui::tr(ui, "Webhook ping 200 OK (42ms)", "Webhook 响应正常 (42ms)"));
            s.emit(IntegrationsEvent.WebhookTested { id: sel_item_id });
            ui.request_animation_frame();
            return;
        }
        let sc_len = s.items[sel_idx].scopes.len;
        for si in 0..sc_len {
            if ui.was_clicked(scope_switch_eid(s.id_str, sel_item_id, si)) {
                s.items[sel_idx].scopes[si].enabled = !s.items[sel_idx].scopes[si].enabled;
                let next_on = s.items[sel_idx].scopes[si].enabled;
                let skey = s.items[sel_idx].scopes[si].key;
                s.emit(IntegrationsEvent.ScopeToggled {
                    id: sel_item_id,
                    scope: skey,
                    enabled: next_on,
                });
                ui.request_animation_frame();
                return;
            }
        }
    }

    // Row connect button clicks (checked before row clicks so clicking `+`/`✓` does NOT open inspector)
    if !s.loading && !s.empty {
        for i in 0..s.items.len {
            if ui.was_clicked(conn_eid(base, s.items[i].id)) {
                s.toggle_connection_idx(i, ui);
                ui.request_animation_frame();
                return;
            }
        }
    }

    // Detect keyboard Space / Return / Escape so Space toggles connection instead of activating a focused row button
    var has_space_key = false;
    var has_enter_key = false;
    var has_escape_key = false;
    for ev in ui.events {
        if ev.ctrl || ev.meta || ev.alt { continue; }
        if ev.kind == kui_ui::UiEventKind.KeyDown {
            let k = ui.event_key_name(ev);
            if k == "Escape" { has_escape_key = true; }
            if k == " " || k == "Space" || k == "space" { has_space_key = true; }
            if k == "Return" || k == "Enter" || k == "enter" { has_enter_key = true; }
        } else if ev.kind == kui_ui::UiEventKind.TextInput {
            if ev.codepoint == 32 { has_space_key = true; }
        }
    }

    // Escape closes inspector (or clears search focus if inspector is already closed)
    if has_escape_key {
        if s.selected_id.len > 0 {
            s.close_inspector();
            ui.request_animation_frame();
            return;
        }
        if search_focused {
            ui.clear_focus();
            return;
        }
    }

    let matched = filter_integrations(s.items, s.filter, s.search_ed.value);

    // Row clicks (suppressed when Space toggled a focused row, or Enter on a stale row)
    let clamped_focus = if matched.len > 0 { min(max(0, s.focused_idx), matched.len - 1) } else { 0 };
    let focused_row_eid: u64 = if matched.len > 0 { row_eid(base, s.items[matched[clamped_focus]].id) } else { 0 };
    let suppress_row_click = (has_space_key && is_row_eid(s, base, ui.clicked_eid))
        || (has_enter_key && is_row_eid(s, base, ui.clicked_eid) && ui.clicked_eid != focused_row_eid);

    if !s.loading && !s.empty && !suppress_row_click {
        for mi in 0..matched.len {
            let idx = matched[mi];
            if ui.was_clicked(row_eid(base, s.items[idx].id)) {
                s.focused_idx = mi;
                s.select_integration_idx(idx);
                ui.request_animation_frame();
                return;
            }
        }
    }

    // Global keyboard shortcuts (when no editor is focused)
    if any_editor_focused || s.loading || s.empty {
        return;
    }

    var has_text_input = false;
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.TextInput {
            has_text_input = true;
        }
    }
    let non_row_click = ui.clicked_eid != 0 && ui.clicked_eid != base && !is_row_eid(s, base, ui.clicked_eid);

    for ev in ui.events {
        if ev.ctrl || ev.meta || ev.alt { continue; }
        if ev.kind != kui_ui::UiEventKind.KeyDown && ev.kind != kui_ui::UiEventKind.TextInput { continue; }
        let k = ui.event_key_name(ev);
        if has_text_input && ev.kind == kui_ui::UiEventKind.KeyDown && k.len == 1 { continue; }
        let cp = ev.codepoint;

        if k == "/" || cp == 47 {
            ui.set_focus(s.search_ed.id, false);
            return;
        }
        if matched.len == 0 {
            continue;
        }
        if k == "Down" || k == "ArrowDown" || k == "down" || k == "j" || cp == 106 {
            s.focused_idx = min(max(0, s.focused_idx) + 1, matched.len - 1);
            ui.set_focus(row_eid(base, s.items[matched[s.focused_idx]].id), true);
            ui.request_animation_frame();
            return;
        }
        if k == "Up" || k == "ArrowUp" || k == "up" || k == "k" || cp == 107 {
            s.focused_idx = max(0, min(s.focused_idx, matched.len - 1) - 1);
            ui.set_focus(row_eid(base, s.items[matched[s.focused_idx]].id), true);
            ui.request_animation_frame();
            return;
        }
        if !non_row_click && (k == "Return" || k == "Enter" || k == "enter" || k == "i" || cp == 105) {
            let target_idx = matched[min(max(0, s.focused_idx), matched.len - 1)];
            s.select_integration_idx(target_idx);
            ui.request_animation_frame();
            return;
        }
        if !non_row_click && (k == " " || k == "Space" || k == "space" || cp == 32) {
            let target_idx = matched[min(max(0, s.focused_idx), matched.len - 1)];
            s.toggle_connection_idx(target_idx, ui);
            ui.request_animation_frame();
            return;
        }
    }
}

// --- Extracted Sub-Builders (Compiler Safety: keep loop bodies lean!) ---

fn render_filter_tab(
    ui: kui_ui::Ui&,
    base: u64,
    flt: IntegrationFilter,
    selected: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let lbl = filter_label(ui, flt);
    var tab = kui_ui::div(ui)
        .id_u64(tab_eid(base, flt))
        .role(kgpui::Role.Tab)
        .aria_label(lbl)
        .tab_index(0)
        .selected(selected)
        .relative()
        .h(28.0)
        .px_pad(10.0)
        .rounded(7.0)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .cursor_pointer()
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(13.0)
                .font_weight(if selected { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if selected { p.ink } else { p.text })
                .whitespace_nowrap()
        );
    if selected && !pill_ready {
        tab = tab.bg(p.chip).border_1().border_color(p.line);
    } else if !selected {
        tab = tab.hover_bg(p.hover);
    }
    tab
}

fn render_row(
    s: const IntegrationsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    item_idx: i64,
    p: kui::ProPalette,
) -> kui_ui::El {
    let item = s.items[item_idx];
    let connected = item.connected;
    let is_selected = s.selected_id.len > 0 && s.selected_id == item.id;
    let btn_aria: u8[>..] = if connected {
        str(kui::tr(ui, "Disconnect", "断开"), " ", item.name)
    } else {
        str(kui::tr(ui, "Connect", "连接"), " ", item.name)
    };

    var connect_btn = kui_ui::div(ui)
        .id_u64(conn_eid(base, item.id))
        .role(kgpui::Role.Button)
        .aria_label(btn_aria)
        .tab_index(0)
        .size(28.0)
        .flex_none()
        .rounded(8.0)
        .bg(if connected { p.primary } else { p.card })
        .hover_bg(if connected { p.primary.opacity(0.88) } else { p.hover })
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui::pro_icon(
            ui,
            if connected { kui::ProIcon.Check } else { kui::ProIcon.Plus },
            15.0,
            if connected { p.on_primary } else { p.text },
        ));
    if !connected {
        connect_btn = connect_btn.border_1().border_color(p.line);
    }

    var name_row = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(5.0)
        .min_w_0()
        .child(
            kui_ui::text_el(ui, item.name)
                .truncate()
                .text_size(14.0)
                .line_height(19.0)
                .font_medium()
                .text_color(p.ink)
        );
    if item.verified {
        name_row = name_row.child(kui::pro_svg(ui, ICON_VERIFIED_BADGE, 14.0, 24.0, p.faint));
    }

    var row_btn = kui_ui::div(ui)
        .id_u64(row_eid(base, item.id))
        .role(kgpui::Role.Button)
        .aria_label(item.name)
        .tab_index(0)
        .selected(is_selected)
        .h(58.0)
        .px_pad(8.0)
        .rounded(12.0)
        .bg(if is_selected { p.select } else { kgpui::transparent_black() })
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(12.0)
        .cursor_pointer()
        .child(render_integration_logo(ui, item.id, item.name, 30.0, p))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(2.0)
                .child(name_row)
                .child(
                    kui_ui::text_el(ui, item.description)
                        .truncate()
                        .text_size(13.0)
                        .line_height(18.0)
                        .text_color(p.muted)
                )
        )
        .child(connect_btn);
    if !is_selected {
        row_btn = row_btn.hover_bg(p.subtle);
    }

    kui_ui::div(ui).ml(-8.0).mr(-8.0).child(row_btn)
}

fn render_grid_pair_row(
    s: const IntegrationsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    left_idx: i64,
    right_idx: i64,
    p: kui::ProPalette,
) -> kui_ui::El {
    let left_wrap = kui_ui::div(ui).flex_1().min_w_0().child(render_row(s, ui, base, left_idx, p));
    var right_wrap = kui_ui::div(ui).flex_1().min_w_0();
    if right_idx >= 0 {
        right_wrap = right_wrap.child(render_row(s, ui, base, right_idx, p));
    }
    kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .gap(32.0)
        .child(left_wrap)
        .child(right_wrap)
}

fn render_grid_pairs(
    s: const IntegrationsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    indices: const i64[:],
    single_col: bool,
    top_mt: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    var grid = kui_ui::div(ui).mt(top_mt).w_full().flex_col();
    if single_col {
        for i in 0..indices.len {
            grid = grid.child(render_row(s, ui, base, indices[i], p));
        }
        return grid;
    }
    var i: i64 = 0;
    while i < indices.len {
        let right_idx: i64 = if i + 1 < indices.len { indices[i + 1] } else { -1 };
        grid = grid.child(render_grid_pair_row(s, ui, base, indices[i], right_idx, p));
        i += 2;
    }
    grid
}

fn render_skel_item(ui: kui_ui::Ui&, ph: f32, name_w: f32, desc_w: f32) -> kui_ui::El {
    kui_ui::div(ui)
        .h(58.0)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, 30.0, 30.0, 8.0, ph))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(7.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, name_w, 12.0, 5.0, ph))
                .child(kui::pro_skeleton_bar_shimmer(ui, desc_w, 10.0, 5.0, ph))
        )
        .child(kui::pro_skeleton_bar_shimmer(ui, 28.0, 28.0, 8.0, ph))
}

fn fract_f32(v: f32) -> f32 {
    v - floor(v as f64) as f32
}

fn render_skel_section(ui: kui_ui::Ui&, sec: i64, single_col: bool, phase: f32) -> kui_ui::El {
    var grid = kui_ui::div(ui).mt(12.0).w_full().flex_col();
    let row_pairs: i64 = if single_col { 6 } else { 3 };
    for r in 0..row_pairs {
        let ph_a = fract_f32(phase + (sec * 6 + r * 2) * 0.06);
        let ph_b = fract_f32(phase + (sec * 6 + r * 2 + 1) * 0.06);
        if single_col {
            grid = grid.child(render_skel_item(ui, ph_a, 84.0, 210.0));
        } else {
            grid = grid.child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .gap(32.0)
                    .child(kui_ui::div(ui).flex_1().min_w_0().child(render_skel_item(ui, ph_a, 78.0, 208.0)))
                    .child(kui_ui::div(ui).flex_1().min_w_0().child(render_skel_item(ui, ph_b, 92.0, 196.0)))
            );
        }
    }
    kui_ui::div(ui)
        .mt(if sec == 0 { 38.0 } else { 46.0 })
        .w_full()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .h(20.0)
                .flex_row()
                .items_center()
                .child(kui::pro_skeleton_bar_shimmer(
                    ui,
                    if sec == 0 { 72.0 } else { 114.0 },
                    13.0,
                    5.0,
                    phase,
                ))
        )
        .child(grid)
}

fn render_skeleton_sections(ui: kui_ui::Ui&, base: u64, single_col: bool, phase: f32) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(key(base, "loading-skeleton"))
        .w_full()
        .flex_col()
        .child(render_skel_section(ui, 0, single_col, phase))
        .child(render_skel_section(ui, 1, single_col, phase))
}

fn render_empty_card(
    ui: kui_ui::Ui&,
    card_eid: u64,
    icon: kui::ProIcon,
    title: const u8[:],
    desc: const u8[:],
    action_eid: u64,
    action_label: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(card_eid)
        .mt(28.0)
        .w_full()
        .p(28.0)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(10.0)
        .rounded(kui::surface_radius())
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .child(
            kui_ui::div(ui)
                .size(40.0)
                .rounded(kui::surface_radius())
                .bg(p.subtle)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, icon, 20.0, p.muted))
        )
        .child(kui_ui::text_el(ui, title).text_size(14.0).font_medium().text_color(p.ink))
        .child(kui_ui::text_el(ui, desc).max_w(380.0).text_size(13.0).text_color(p.muted).text_center())
        .child(
            kui_ui::div(ui).mt(4.0).child(int_btn(
                ui,
                action_eid,
                action_label,
                false,
                kui::ProIcon.Plus,
                kui::ProBtnStyle.Secondary,
                true,
            ))
        )
}

fn render_category_section(
    s: const IntegrationsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    cat_idx: i64,
    cat: IntegrationCategory,
    matched: const i64[:],
    allow_collapse: bool,
    single_col: bool,
    first_section: bool,
    p: kui::ProPalette,
) -> kui_ui::El, bool {
    var sec_all: i64[..32] = [];
    for mi in 0..matched.len {
        let idx = matched[mi];
        if s.items[idx].category == cat {
            sec_all.push(idx);
        }
    }
    if sec_all.len == 0 {
        return kui_ui::div(ui), false;
    }

    let expanded = s.expanded_categories[cat_idx] || !allow_collapse;
    var base_indices: i64[..32] = [];
    var hidden_indices: i64[..32] = [];
    for i in 0..sec_all.len {
        let idx = sec_all[i];
        if allow_collapse && s.items[idx].collapsed_by_default {
            hidden_indices.push(idx);
        } else {
            base_indices.push(idx);
        }
    }

    let top_margin: f32 = if first_section { 38.0 } else { 46.0 };
    var section = kui_ui::div(ui)
        .mt(top_margin)
        .w_full()
        .flex_col()
        .child(
            kui_ui::text_el(ui, cat_title(ui, cat))
                .text_size(15.0)
                .line_height(20.0)
                .font_medium()
                .text_color(p.ink)
        )
        .child(render_grid_pairs(s, ui, base, base_indices, single_col, 12.0, p));

    if allow_collapse && hidden_indices.len > 0 {
        let cid = cat_as_id(cat);
        let hidden_rows: i64 = if single_col { hidden_indices.len } else { (hidden_indices.len + 1) / 2 };
        let fold_amt = kui::pro_phase(ui, key(base, str("cat-more-phase-", cid)), expanded, 0.24, 0.18);
        if fold_amt > 0.001 {
            let overflow_grid = render_grid_pairs(s, ui, base, hidden_indices, single_col, 0.0, p);
            section = section.child(kui::pro_fold(
                ui,
                key(base, str("cat-more-fold-", cid)),
                fold_amt,
                hidden_rows * 58.0,
                overflow_grid,
            ));
        }

        if !expanded {
            let summary_text = format_more_label_for_indices(s.items, hidden_indices, kui::tr(ui, "more", "项更多"));
            var logo_cluster = kui_ui::div(ui)
                .p(3.0)
                .rounded(9.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .gap(3.0);
            let preview_n = min(3, hidden_indices.len);
            for pi in 0..preview_n {
                let p_item = s.items[hidden_indices[pi]];
                logo_cluster = logo_cluster.child(render_integration_logo(ui, p_item.id, p_item.name, 20.0, p));
            }
            section = section.child(
                kui_ui::div(ui)
                    .mt(8.0)
                    .flex_row()
                    .child(
                        kui_ui::div(ui)
                            .id_u64(key(base, str("more-", cid)))
                            .role(kgpui::Role.Button)
                            .aria_label(summary_text)
                            .tab_index(0)
                            .py_pad(4.0)
                            .pl(4.0)
                            .pr(8.0)
                            .rounded(10.0)
                            .hover_bg(p.chip)
                            .focus_ring(p.focus)
                            .flex_row()
                            .items_center()
                            .gap(10.0)
                            .cursor_pointer()
                            .child(logo_cluster)
                            .child(kui_ui::text_el(ui, summary_text).text_size(13.0).text_color(p.text))
                            .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 14.0, p.faint))
                    )
            );
        } else {
            let less_lbl = kui::tr(ui, "Show fewer", "收起更多");
            section = section.child(
                kui_ui::div(ui)
                    .mt(8.0)
                    .flex_row()
                    .child(
                        kui_ui::div(ui)
                            .id_u64(key(base, str("less-", cid)))
                            .role(kgpui::Role.Button)
                            .aria_label(less_lbl)
                            .tab_index(0)
                            .h(28.0)
                            .px_pad(8.0)
                            .rounded(8.0)
                            .hover_bg(p.chip)
                            .focus_ring(p.focus)
                            .flex_row()
                            .items_center()
                            .gap(5.0)
                            .cursor_pointer()
                            .child(kui_ui::text_el(ui, less_lbl).text_size(12.5).text_color(p.muted))
                            .child(kui::pro_icon(ui, kui::ProIcon.ChevronUp, 13.0, p.faint))
                    )
            );
        }
    }

    return section, true;
}

// --- Inspector Panel Body (`integrations.rs:1166-1483`) ---

fn render_scope_card(
    ui: kui_ui::Ui&,
    id_str: const u8[:],
    item_id: const u8[:],
    si: i64,
    sc: IntegrationScope,
    p: kui::ProPalette,
) -> kui_ui::El {
    let sc_id_str = str(id_str, "-scope-sw-", item_id, "-", si);
    let sc_eid = kui_ui::eid_hash(sc_id_str);
    // Switch already reconciled in update(); invert pre-click value when clicked this frame so pro_switch_aria renders matching state.
    let sc_in = if ui.was_clicked(sc_eid) { !sc.enabled } else { sc.enabled };
    let sw_el, _ = kui::pro_switch_aria(ui, sc_id_str, sc_in, str("Scope ", sc.key), 34.0, 20.0, false);

    kui_ui::div(ui)
        .p(10.0)
        .rounded(9.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, sc.key).text_size(12.5).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, sc.description).text_size(11.5).line_height(16.0).text_color(p.muted))
        )
        .child(sw_el)
}

fn render_inspector_body(
    s: const IntegrationsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    item_idx: i64,
    p: kui::ProPalette,
) -> kui_ui::El {
    let item = s.items[item_idx];

    var name_h = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(5.0)
        .min_w_0()
        .child(
            kui_ui::text_el(ui, item.name)
                .text_size(15.0)
                .font_semibold()
                .text_color(p.strong)
                .truncate()
        );
    if item.verified {
        name_h = name_h.child(kui::pro_svg(ui, ICON_VERIFIED_BADGE, 14.0, 24.0, p.blue));
    }

    // Connection toggle switch via pro_switch_aria (use_blue: false, zero duplicate visible label!)
    let conn_sw_str = str(s.id_str, "-insp-sw-", item.id);
    let conn_sw_eid = kui_ui::eid_hash(conn_sw_str);
    let conn_sw_in = if ui.was_clicked(conn_sw_eid) { !item.connected } else { item.connected };
    let conn_sw, _ = kui::pro_switch_aria(ui, conn_sw_str, conn_sw_in, str("Toggle ", item.name), 34.0, 20.0, false);

    // Permissions & scopes section
    let total_sc = item.scopes.len;
    var enabled_sc: i64 = 0;
    for si in 0..total_sc {
        if item.scopes[si].enabled {
            enabled_sc += 1;
        }
    }
    let sc_ratio: f32 = if total_sc == 0 { 0.0 } else { (enabled_sc * 1.0) / (total_sc * 1.0) };

    var scopes_hdr = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .justify_between()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Permissions & scopes", "权限范围")).text_size(11.5).font_medium().text_color(p.muted));
    if total_sc > 0 {
        scopes_hdr = scopes_hdr.child(kui_ui::text_el(ui, str(enabled_sc, "/", total_sc)).text_size(11.0).text_color(p.faint));
    }

    var scopes_col = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(8.0)
        .child(scopes_hdr);
    if total_sc > 0 {
        scopes_col = scopes_col.child(kui::pro_spring_bar_keyed(
            ui,
            key(base, str("scopes-bar-", item.id)),
            sc_ratio,
            if item.connected { p.green } else { p.blue },
            p.chip,
            4.0,
            2.0,
        ));
    }
    for si in 0..total_sc {
        scopes_col = scopes_col.child(render_scope_card(ui, s.id_str, item.id, si, item.scopes[si], p));
    }

    let action_lbl: u8[>..] = if item.connected {
        str(kui::tr(ui, "Disconnect", "断开连接"), " ", item.name)
    } else {
        str(kui::tr(ui, "Connect", "立即连接"), " ", item.name)
    };
    let action_btn = int_btn(
        ui,
        key(base, "insp-conn-action"),
        action_lbl,
        true,
        if item.connected { kui::ProIcon.Close } else { kui::ProIcon.Plus },
        if item.connected { kui::ProBtnStyle.Danger } else { kui::ProBtnStyle.Primary },
        false,
    );

    let ping_btn = int_btn(
        ui,
        key(base, "test-webhook"),
        kui::tr(ui, "Ping", "测试"),
        true,
        kui::ProIcon.Refresh,
        kui::ProBtnStyle.Secondary,
        true,
    );

    let conn_sub: const u8[:] = if item.connected {
        item.account
    } else {
        kui::tr(ui, "Authorize OAuth 2.0 access", "使用 OAuth 2.0 授权访问")
    };
    let wh_sub: const u8[:] = if item.connected {
        item.sync_status
    } else {
        kui::tr(ui, "No active webhook deliveries", "连接后自动开启实时同步")
    };

    kui_ui::div(ui)
        .w_full()
        .p(12.0)
        .flex_col()
        .gap(14.0)
        .child(
            kui_ui::div(ui)
                .p(12.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(10.0)
                        .child(render_integration_logo(ui, item.id, item.name, 36.0, p))
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w_0()
                                .flex_col()
                                .gap(2.0)
                                .child(name_h)
                                .child(kui_ui::text_el(ui, cat_title(ui, item.category)).text_size(12.0).text_color(p.muted))
                        )
                        .child(kui::pro_badge(
                            ui,
                            if item.connected { kui::tr(ui, "Connected", "已连接") } else { kui::tr(ui, "Available", "未连接") },
                            if item.connected { kui::ProTone.Green } else { kui::ProTone.Neutral },
                            item.connected,
                        ))
                )
                .child(kui_ui::text_el(ui, item.description).text_size(12.5).line_height(18.0).text_color(p.text))
        )
        .child(
            kui_ui::div(ui)
                .p(12.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .gap(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Workspace connection", "工作区连接开关")).text_size(13.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, conn_sub).text_size(12.0).text_color(p.muted).truncate())
                )
                .child(conn_sw)
        )
        .child(
            kui_ui::div(ui)
                .p(12.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Webhook & sync status", "Webhook 与同步状态")).text_size(12.0).font_medium().text_color(p.ink))
                        .child(ping_btn)
                )
                .child(kui_ui::text_el(ui, wh_sub).text_size(12.0).text_color(p.muted))
        )
        .child(scopes_col)
        .child(kui_ui::div(ui).pt(2.0).child(action_btn))
}

// --- Inner Page Renderer (`integrations.rs:1485-2025`) ---

fn render_page(
    s: IntegrationsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    page_w: f32,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let single_col = page_w < 700.0;
    let compact = page_w < 560.0;

    let query: const u8[:] = s.search_ed.value;
    let has_query = trim_slice(query).len > 0;

    let skel_phase: f32 = if s.loading && !rm {
        ui.request_animation_frame();
        let elapsed = max(0.0, (kui_ui::now_secs() - s.started_at) as f32);
        fract_f32(elapsed * 0.75)
    } else {
        0.25
    };

    // Filter tabs (`All`, `Connected`, `Available`) with sliding `pro_pill_indicator`
    let tabs_surface = key(base, "int-flt-pill");
    let active_tab_eid = tab_eid(base, s.filter);
    let pill_ready = ui.bounds_of(tabs_surface).size.width >= 1.0
        && ui.bounds_of(active_tab_eid).size.height >= 1.0;
    var tabs_el = kui_ui::div(ui)
        .id_u64(tabs_surface)
        .relative()
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(kui::pro_pill_indicator(
            ui,
            tabs_surface,
            active_tab_eid,
            7.0,
            p.chip,
            p.line,
            false,
        ));
    let flts = all_filters();
    for fi in 0..3 {
        tabs_el = tabs_el.child(render_filter_tab(ui, base, flts[fi], s.filter == flts[fi], pill_ready, p));
    }

    // Search box with live persistent `search_ed` and clear `x` button
    let search_focused = ui.is_focused(s.search_ed.id);
    var search_box = kui_ui::div(ui)
        .id_u64(key(base, "search-box"))
        .h(28.0)
        .w(if compact { 164.0 } else { 208.0 })
        .px_pad(9.0)
        .rounded(6.0)
        .bg(p.card)
        .border_1()
        .border_color(if search_focused { p.focus } else { p.line })
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Search, 14.0, p.muted))
        .child(kui::input_line(
            ui,
            s.search_ed,
            kui::tr(ui, "Search integrations...", "搜索集成应用..."),
            13.0,
            22.0,
            p.ink,
            p.muted,
            p.accent_soft,
        ));
    if has_query {
        search_box = search_box.child(
            kui_ui::div(ui)
                .id_u64(key(base, "clear-search"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Clear search", "清空搜索"))
                .tab_index(0)
                .size(16.0)
                .flex_none()
                .rounded(4.0)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
        );
    }

    let req_btn = int_btn(
        ui,
        key(base, "req-btn"),
        kui::tr(ui, "Request", "申请集成"),
        true,
        kui::ProIcon.Plus,
        kui::ProBtnStyle.Primary,
        true,
    );

    let toolbar = kui_ui::div(ui)
        .mt(24.0)
        .py_pad(6.0)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(tabs_el)
        .child(
            kui_ui::div(ui)
                .relative()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(search_box)
                .child(req_btn)
        );

    // Request integration popover (`Role.Dialog`, `w(276)`, `shadow_md()`, `pro_phase` + `pro_fold`, click-outside scrim)
    let req_a = kui::pro_phase(ui, key(base, "req-pres"), s.request_open, 0.20, 0.14);
    var has_req_fold = false;
    var req_fold_el = kui_ui::div(ui);
    if req_a > 0.001 {
        has_req_fold = true;
        let req_focused = ui.is_focused(s.request_ed.id);
        let req_title = kui::tr(ui, "Request an integration", "申请新集成");
        var req_dialog_box = kui_ui::div(ui)
            .id_u64(key(base, "request-popover"))
            .role(kgpui::Role.Dialog)
            .aria_label(req_title)
            .w(276.0)
            .p(14.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .flex_col()
            .gap(8.0)
            .relative()
            .top(-4.0 * (1.0 - req_a))
            .opacity(req_a)
            .child(kui_ui::text_el(ui, req_title).text_size(13.0).font_medium().text_color(p.ink))
            .child(
                kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "Tell us which tool your team wants to connect next.",
                        "告诉我们您的团队希望接入哪款工具。",
                    ),
                )
                .text_size(12.5)
                .line_height(17.0)
                .text_color(p.muted)
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "req-input-box"))
                    .h(30.0)
                    .px_pad(9.0)
                    .rounded(7.0)
                    .bg(p.panel)
                    .border_1()
                    .border_color(if req_focused { p.focus } else { p.line })
                    .flex_row()
                    .items_center()
                    .child(kui::input_line(
                        ui,
                        s.request_ed,
                        kui::tr(ui, "App name or URL", "应用名称或网址"),
                        13.0,
                        24.0,
                        p.ink,
                        p.muted,
                        p.accent_soft,
                    ))
            )
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .justify_end()
                    .gap(6.0)
                    .child(int_btn(
                        ui,
                        key(base, "req-cancel"),
                        kui::tr(ui, "Cancel", "取消"),
                        false,
                        kui::ProIcon.Close,
                        kui::ProBtnStyle.Ghost,
                        true,
                    ))
                    .child(int_btn(
                        ui,
                        key(base, "req-submit"),
                        kui::tr(ui, "Send request", "提交申请"),
                        false,
                        kui::ProIcon.Plus,
                        kui::ProBtnStyle.Primary,
                        true,
                    ))
            );
        if s.request_open {
            req_dialog_box = req_dialog_box.overlay().z_index(14);
        }
        let req_row = kui_ui::div(ui)
            .mt(8.0)
            .w_full()
            .flex_row()
            .justify_end()
            .child(req_dialog_box);
        req_fold_el = kui::pro_fold(ui, key(base, "req-fold"), req_a, 168.0, req_row);
    }

    // Content body: loading wins over empty per spec (`integrations.rs:1735`)!
    let matched = filter_integrations(s.items, s.filter, query);
    var content_el = kui_ui::div(ui);
    if s.loading {
        content_el = render_skeleton_sections(ui, base, single_col, skel_phase);
    } else if s.empty || s.items.len == 0 {
        content_el = render_empty_card(
            ui,
            key(base, "empty-state"),
            kui::ProIcon.Grid,
            kui::tr(ui, "No integrations yet", "暂无可用集成"),
            kui::tr(
                ui,
                "Request the tools your team relies on and we will notify you when they ship.",
                "提交团队常用的工具需求，上线后我们将第一时间通知您。",
            ),
            key(base, "empty-req"),
            kui::tr(ui, "Request integration", "申请集成"),
            p,
        );
    } else if matched.len == 0 {
        content_el = render_empty_card(
            ui,
            key(base, "no-match-state"),
            kui::ProIcon.Search,
            kui::tr(ui, "No matching integrations", "未找到匹配的集成"),
            kui::tr(
                ui,
                "Try another search term, switch tabs, or request a new connector.",
                "请改用其他关键词、切换筛选标签或直接申请新连接器。",
            ),
            key(base, "clear-empty-flt"),
            kui::tr(ui, "Show all integrations", "显示全部集成"),
            p,
        );
    } else {
        let allow_collapse = s.filter == IntegrationFilter.All && !has_query;
        var sections_col = kui_ui::div(ui).w_full().flex_col();
        var rendered_any = false;
        let cats = all_categories();
        for ci in 0..3 {
            let sec_el, has_sec = render_category_section(
                s,
                ui,
                base,
                ci,
                cats[ci],
                matched,
                allow_collapse,
                single_col,
                !rendered_any,
                p,
            );
            if has_sec {
                rendered_any = true;
                sections_col = sections_col.child(sec_el);
            }
        }
        content_el = sections_col;
    }

    let dir_key: i64 = filter_to_i64(s.filter)
        + (if s.loading { 10 } else { 0 })
        + (if s.empty { 100 } else { 0 });
    let dir_vtx = kui::pro_view_transition(ui, key(base, "int-dir-vtx"), dir_key, content_el).flex_none();

    var inner = kui_ui::div(ui)
        .id_u64(key(base, "inner"))
        .w_full()
        .max_w(1021.0)
        .flex_none()
        .px_pad(if compact { 16.0 } else { 32.0 })
        .pt(40.0)
        .pb(64.0)
        .flex_col()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Integrations", "集成"))
                .text_size(if compact { 20.0 } else { 24.0 })
                .line_height(if compact { 26.0 } else { 32.0 })
                .font_medium()
                .text_color(p.strong)
        )
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Connect the tools your team already uses and work with them right in the chat.",
                    "连接团队已经在使用的工具，并直接在对话中协同处理。",
                ),
            )
            .mt(4.0)
            .text_size(13.0)
            .line_height(20.0)
            .text_color(p.text)
        )
        .child(toolbar);
    if has_req_fold {
        inner = inner.child(req_fold_el);
    }
    inner = inner.child(dir_vtx);

    var page = kui_ui::div(ui)
        .id_u64(key(base, "page"))
        .relative()
        .size_full()
        .min_h_0()
        .bg(p.panel)
        .overflow_hidden()
        .flex_col();

    // Click-outside scrim mounted BEFORE scroll so req-dialog (later overlay) sits cleanly above it!
    if s.request_open {
        page = page.child(
            kui_ui::div(ui)
                .id_u64(key(base, "req-scrim"))
                .absolute()
                .overlay()
                .z_index(12)
                .inset_0()
        );
    }

    page = page.child(
        kui_ui::div(ui)
            .id_u64(key(base, "scroll"))
            .flex_1()
            .min_h_0()
            .w_full()
            .overflow_y_scroll()
            .flex_col()
            .items_center()
            .child(inner)
    );

    if s.toast_msg.len > 0 {
        page = page.child(kui::pro_timed_toast(ui, key(base, "toast"), s.toast_timer, s.toast_msg));
    }
    page
}

// --- Top-Level Screen Renderer (Full AppShell Chat Preset + Inset Inspector + Standalone) ---

fn render(s: IntegrationsScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    s.update(ui, base, shell_base);

    if s.standalone {
        let measured = ui.bounds_of(key(base, "page")).size.width;
        let vp_changed = abs(ui.viewport_w - s.last_vp_w) > 0.5;
        s.last_vp_w = ui.viewport_w;
        if measured <= 1.0 {
            ui.request_animation_frame();
        }
        let page_w = if measured > 1.0 && !vp_changed { measured } else { max(1.0, ui.viewport_w) };
        s.page_width = page_w;
        return s.render_page(ui, base, page_w);
    }

    // Keep AppShell work_area disabled (matching `integrations.rs:657`) while panel_open drives the custom inspector
    s.shell.has_work_area = false;
    let side_w = s.shell.page_sidebar_width(ui, shell_base);
    let was_open = s.shell.panel_open;
    let insp_w = s.shell.page_panel_width(ui, shell_base);
    if was_open && !s.shell.panel_open {
        s.selected_id.resize(0);
        ui.request_animation_frame();
    }

    var panel_idx: i32 = -1;
    var eff_insp_w: f32 = 0.0;
    if insp_w > 1.0 && ui.viewport_w >= 860.0 {
        let active_id: const u8[:] = if s.selected_id.len > 0 { s.selected_id } else { s.last_selected_id };
        let item_idx = s.find_item_idx(active_id);
        if item_idx >= 0 {
            let insp_body = s.render_inspector_body(ui, base, item_idx, p);
            let panel = s.shell.inspector_panel(ui, shell_base, s.items[item_idx].name, kui::ProIcon.Grid, insp_body);
            panel_idx = panel.idx;
            eff_insp_w = insp_w;
        }
    }

    let inset: f32 = if side_w == 0.0 { 16.0 } else if eff_insp_w > 1.0 { 4.0 } else { 8.0 };
    let fallback_w = max(1.0, ui.viewport_w - side_w - eff_insp_w - inset - 2.0);
    let measured = ui.bounds_of(key(base, "page")).size.width;
    let vp_changed = abs(ui.viewport_w - s.last_vp_w) > 0.5;
    s.last_vp_w = ui.viewport_w;
    let page_w = if measured > 1.0 && !vp_changed && abs(measured - fallback_w) < 60.0 {
        measured
    } else {
        fallback_w
    };
    s.page_width = page_w;

    let page = s.render_page(ui, base, page_w);

    let ws_str: const u8[:] = if s.workspace.len > 0 { s.workspace } else { "Acme" };
    let uname_str: const u8[:] = if s.user_name.len > 0 { s.user_name } else { "Alex Morgan" };
    let uemail_str: const u8[:] = if s.user_email.len > 0 { s.user_email } else { "alex@acme.ai" };

    let root = s.shell.app_shell_page(
        ui,
        page,
        true,
        shell_base,
        ws_str,
        uname_str,
        uemail_str,
        [],
        [],
        panel_idx,
        eff_insp_w,
    );

    if s.shell.last_event == kui::AppShellEvent.Navigate {
        s.emit(IntegrationsEvent.Navigate { label: buf64(s.shell.last_event_arg) });
    }
    root
}

// --- Session-Isolated Preview Demo (exact signature exported to registry/components/mod.k) ---

var previews: IntegrationsScreen[16] = [IntegrationsScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("integrations:preview") {
        init_screen(s, "integrations");
    }
    s.render(ui)
}
