// Integrations — App directory with All/Connected/Available tabs, all 22 upstream brand connectors
// across Popular/Google/Communication categories, collapsible overflow groups, Request form,
// one-click connect toggles, and right-hand OAuth permissions inspector inside AppShell.
// Faithful pure-K source-to-source port of KUI registry/src/components/integrations.rs.

namespace kui_integrations;

import std;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;
import components.app_shell;

let ICON_VERIFIED_BADGE: const u8[:] = "<path d=\"M18.9905 19H19M18.9905 19C18.3678 19.6175 17.2393 19.4637 16.4479 19.4637C15.4765 19.4637 15.0087 19.6537 14.3154 20.347C13.7251 20.9374 12.9337 22 12 22C11.0663 22 10.2749 20.9374 9.68457 20.347C8.99128 19.6537 8.52349 19.4637 7.55206 19.4637C6.76068 19.4637 5.63218 19.6175 5.00949 19C4.38181 18.3776 4.53628 17.2444 4.53628 16.4479C4.53628 15.4414 4.31616 14.9786 3.59938 14.2618C2.53314 13.1956 2.00002 12.6624 2 12C2.00001 11.3375 2.53312 10.8044 3.59935 9.73817C4.2392 9.09832 4.53628 8.46428 4.53628 7.55206C4.53628 6.76065 4.38249 5.63214 5 5.00944C5.62243 4.38178 6.7556 4.53626 7.55208 4.53626C8.46427 4.53626 9.09832 4.2392 9.73815 3.59937C10.8044 2.53312 11.3375 2 12 2C12.6625 2 13.1956 2.53312 14.2618 3.59937C14.9015 4.23907 15.5355 4.53626 16.4479 4.53626C17.2393 4.53626 18.3679 4.38247 18.9906 5C19.6182 5.62243 19.4637 6.75559 19.4637 7.55206C19.4637 8.55858 19.6839 9.02137 20.4006 9.73817C21.4669 10.8044 22 11.3375 22 12C22 12.6624 21.4669 13.1956 20.4006 14.2618C19.6838 14.9786 19.4637 15.4414 19.4637 16.4479C19.4637 17.2444 19.6182 18.3776 18.9905 19Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M9 12.8929C9 12.8929 10.2 13.5447 10.8 14.5C10.8 14.5 12.6 10.75 15 9.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let MARK_NOTION: const u8[:] = "<path fill=\"currentColor\" d=\"M4.459 4.208c.746.606 1.026.56 2.428.466l13.215-.793c.28 0 .047-.28-.046-.326L17.86 1.968c-.42-.326-.981-.7-2.055-.607L3.01 2.295c-.466.046-.56.28-.374.466zm.793 3.08v13.904c0 .747.373 1.027 1.214.98l14.523-.84c.841-.046.935-.56.935-1.167V6.354c0-.606-.233-.933-.748-.887l-15.177.887c-.56.047-.747.327-.747.933zm14.337.745c.093.42 0 .84-.42.888l-.7.14v10.264c-.608.327-1.168.514-1.635.514-.748 0-.935-.234-1.495-.933l-4.577-7.186v6.952L12.21 19s0 .84-1.168.84l-3.222.186c-.093-.186 0-.653.327-.746l.84-.233V9.854L7.822 9.76c-.094-.42.14-1.026.793-1.073l3.456-.233 4.764 7.279v-6.44l-1.215-.139c-.093-.514.28-.887.747-.933zM1.936 1.035l13.31-.98c1.634-.14 2.055-.047 3.082.7l4.249 2.986c.7.513.934.653.934 1.213v16.378c0 1.026-.373 1.634-1.68 1.726l-15.458.934c-.98.047-1.448-.093-1.962-.747l-3.129-4.06c-.56-.747-.793-1.306-.793-1.96V2.667c0-.839.374-1.54 1.447-1.632z\"></path>";
let MARK_LINEAR: const u8[:] = "<path fill=\"currentColor\" d=\"M2.886 4.18A11.982 11.982 0 0 1 11.99 0C18.624 0 24 5.376 24 12.009c0 3.64-1.62 6.903-4.18 9.105L2.887 4.18ZM1.817 5.626l16.556 16.556c-.524.33-1.075.62-1.65.866L.951 7.277c.247-.575.537-1.126.866-1.65ZM.322 9.163l14.515 14.515c-.71.172-1.443.282-2.195.322L0 11.358a12 12 0 0 1 .322-2.195Zm-.17 4.862 9.823 9.824a12.02 12.02 0 0 1-9.824-9.824Z\"></path>";
let MARK_FIGMA_COLOR: const u8[:] = "<path d=\"M19 28.5a9.5 9.5 0 1 1 19 0 9.5 9.5 0 0 1-19 0Z\" fill=\"#1ABCFE\"></path><path d=\"M0 47.5A9.5 9.5 0 0 1 9.5 38H19v9.5a9.5 9.5 0 1 1-19 0Z\" fill=\"#0ACF83\"></path><path d=\"M19 0v19h9.5a9.5 9.5 0 1 0 0-19H19Z\" fill=\"#FF7262\"></path><path d=\"M0 9.5A9.5 9.5 0 0 0 9.5 19H19V0H9.5A9.5 9.5 0 0 0 0 9.5Z\" fill=\"#F24E1E\"></path><path d=\"M0 28.5A9.5 9.5 0 0 0 9.5 38H19V19H9.5A9.5 9.5 0 0 0 0 28.5Z\" fill=\"#A259FF\"></path>";
let MARK_GITHUB: const u8[:] = "<path fill=\"currentColor\" d=\"M12 .297c-6.63 0-12 5.373-12 12 0 5.303 3.438 9.8 8.205 11.385.6.113.82-.258.82-.577 0-.285-.01-1.04-.015-2.04-3.338.724-4.042-1.61-4.042-1.61C4.422 18.07 3.633 17.7 3.633 17.7c-1.087-.744.084-.729.084-.729 1.205.084 1.838 1.236 1.838 1.236 1.07 1.835 2.809 1.305 3.495.998.108-.776.417-1.305.76-1.605-2.665-.3-5.466-1.332-5.466-5.93 0-1.31.465-2.38 1.235-3.22-.135-.303-.54-1.523.105-3.176 0 0 1.005-.322 3.3 1.23.96-.267 1.98-.399 3-.405 1.02.006 2.04.138 3 .405 2.28-1.552 3.285-1.23 3.285-1.23.645 1.653.24 2.873.12 3.176.765.84 1.23 1.91 1.23 3.22 0 4.61-2.805 5.625-5.475 5.92.42.36.81 1.096.81 2.22 0 1.606-.015 2.896-.015 3.286 0 .315.21.69.825.57C20.565 22.092 24 17.592 24 12.297c0-6.627-5.373-12-12-12\"></path>";
let MARK_HUBSPOT: const u8[:] = "<path fill=\"currentColor\" d=\"M18.164 7.93V5.084a2.198 2.198 0 001.267-1.978v-.067A2.2 2.2 0 0017.238.845h-.067a2.2 2.2 0 00-2.193 2.193v.067a2.196 2.196 0 001.252 1.973l.013.006v2.852a6.22 6.22 0 00-2.969 1.31l.012-.01-7.828-6.095A2.497 2.497 0 104.3 4.656l-.012.006 7.697 5.991a6.176 6.176 0 00-1.038 3.446c0 1.343.425 2.588 1.147 3.607l-.013-.02-2.342 2.343a1.968 1.968 0 00-.58-.095h-.002a2.033 2.033 0 102.033 2.033 1.978 1.978 0 00-.1-.595l.005.014 2.317-2.317a6.247 6.247 0 104.782-11.134l-.036-.005zm-.964 9.378a3.206 3.206 0 113.215-3.207v.002a3.206 3.206 0 01-3.207 3.207z\"></path>";
let MARK_STRIPE: const u8[:] = "<path fill=\"currentColor\" d=\"M13.976 9.15c-2.172-.806-3.356-1.426-3.356-2.409 0-.831.683-1.305 1.901-1.305 2.227 0 4.515.858 6.09 1.631l.89-5.494C18.252.975 15.697 0 12.165 0 9.667 0 7.589.654 6.104 1.872 4.56 3.147 3.757 4.992 3.757 7.218c0 4.039 2.467 5.76 6.476 7.219 2.585.92 3.445 1.574 3.445 2.583 0 .98-.84 1.545-2.354 1.545-1.875 0-4.965-.921-6.99-2.109l-.9 5.555C5.175 22.99 8.385 24 11.714 24c2.641 0 4.843-.624 6.328-1.813 1.664-1.305 2.525-3.236 2.525-5.732 0-4.128-2.524-5.851-6.594-7.305h.003z\"></path>";
let MARK_ZAPIER: const u8[:] = "<path fill=\"currentColor\" d=\"M18.5 10.75H14.56l2.79-2.79-1.77-1.77-2.79 2.79V4.99h-2.5v3.99L7.5 6.19 5.73 7.96l2.79 2.79H4.53v2.5h3.99l-2.79 2.79 1.77 1.77 2.79-2.79v3.99h2.5v-3.99l2.79 2.79 1.77-1.77-2.79-2.79h3.94v-2.5Z\"></path>";
let MARK_AIRTABLE: const u8[:] = "<path fill=\"currentColor\" d=\"M11.992 1.966c-.434 0-.87.086-1.28.257L1.779 5.917c-.503.208-.49.908.012 1.116l8.982 3.558a3.266 3.266 0 0 0 2.454 0l8.982-3.558c.503-.196.503-.908.012-1.116l-8.957-3.694a3.255 3.255 0 0 0-1.272-.257zM23.4 8.056a.589.589 0 0 0-.222.045l-10.012 3.877a.612.612 0 0 0-.38.564v8.896a.6.6 0 0 0 .821.552L23.62 18.1a.583.583 0 0 0 .38-.551V8.653a.6.6 0 0 0-.6-.596zM.676 8.095a.644.644 0 0 0-.48.19C.086 8.396 0 8.53 0 8.69v8.355c0 .442.515.737.908.54l6.27-3.006.307-.147 2.969-1.436c.466-.22.43-.908-.061-1.092L.883 8.138a.57.57 0 0 0-.207-.044z\"></path>";
let MARK_GOOGLE_ANALYTICS: const u8[:] = "<path fill=\"currentColor\" d=\"M22.84 2.9982v17.9987c.0086 1.6473-1.3197 2.9897-2.967 2.9984a2.9808 2.9808 0 01-.3677-.0208c-1.528-.226-2.6477-1.5558-2.6105-3.1V3.1204c-.0369-1.5458 1.0856-2.8762 2.6157-3.1 1.6361-.1915 3.1178.9796 3.3093 2.6158.014.1201.0208.241.0202.3619zM4.1326 18.0548c-1.6417 0-2.9726 1.331-2.9726 2.9726C1.16 22.6691 2.4909 24 4.1326 24s2.9726-1.3309 2.9726-2.9726-1.331-2.9726-2.9726-2.9726zm7.8728-9.0098c-.0171 0-.0342 0-.0513.0003-1.6495.0904-2.9293 1.474-2.891 3.1256v7.9846c0 2.167.9535 3.4825 2.3505 3.763 1.6118.3266 3.1832-.7152 3.5098-2.327.04-.1974.06-.3983.0593-.5998v-8.9585c.003-1.6474-1.33-2.9852-2.9773-2.9882z\"></path>";
let MARK_ZOOM: const u8[:] = "<path fill=\"currentColor\" d=\"M5.033 14.649H.743a.74.74 0 0 1-.686-.458.74.74 0 0 1 .16-.808L3.19 10.41H1.06A1.06 1.06 0 0 1 0 9.35h3.957c.301 0 .57.18.686.458a.74.74 0 0 1-.161.808L1.51 13.59h2.464c.585 0 1.06.475 1.06 1.06zM24 11.338c0-1.14-.927-2.066-2.066-2.066-.61 0-1.158.265-1.537.686a2.061 2.061 0 0 0-1.536-.686c-1.14 0-2.066.926-2.066 2.066v3.311a1.06 1.06 0 0 0 1.06-1.06v-2.251a1.004 1.004 0 0 1 2.013 0v2.251c0 .586.474 1.06 1.06 1.06v-3.311a1.004 1.004 0 0 1 2.012 0v2.251c0 .586.475 1.06 1.06 1.06zM16.265 12a2.728 2.728 0 1 1-5.457 0 2.728 2.728 0 0 1 5.457 0zm-1.06 0a1.669 1.669 0 1 0-3.338 0 1.669 1.669 0 0 0 3.338 0zm-4.82 0a2.728 2.728 0 1 1-5.458 0 2.728 2.728 0 0 1 5.457 0zm-1.06 0a1.669 1.669 0 1 0-3.338 0 1.669 1.669 0 0 0 3.338 0z\"></path>";
let MARK_DISCORD: const u8[:] = "<path fill=\"currentColor\" d=\"M20.317 4.3698a19.7913 19.7913 0 00-4.8851-1.5152.0741.0741 0 00-.0785.0371c-.211.3753-.4447.8648-.6083 1.2495-1.8447-.2762-3.68-.2762-5.4868 0-.1636-.3933-.4058-.8742-.6177-1.2495a.077.077 0 00-.0785-.037 19.7363 19.7363 0 00-4.8852 1.515.0699.0699 0 00-.0321.0277C.5334 9.0458-.319 13.5799.0992 18.0578a.0824.0824 0 00.0312.0561c2.0528 1.5076 4.0413 2.4228 5.9929 3.0294a.0777.0777 0 00.0842-.0276c.4616-.6304.8731-1.2952 1.226-1.9942a.076.076 0 00-.0416-.1057c-.6528-.2476-1.2743-.5495-1.8722-.8923a.077.077 0 01-.0076-.1277c.1258-.0943.2517-.1923.3718-.2914a.0743.0743 0 01.0776-.0105c3.9278 1.7933 8.18 1.7933 12.0614 0a.0739.0739 0 01.0785.0095c.1202.099.246.1981.3728.2924a.077.077 0 01-.0066.1276 12.2986 12.2986 0 01-1.873.8914.0766.0766 0 00-.0407.1067c.3604.698.7719 1.3628 1.225 1.9932a.076.076 0 00.0842.0286c1.961-.6067 3.9495-1.5219 6.0023-3.0294a.077.077 0 00.0313-.0552c.5004-5.177-.8382-9.6739-3.5485-13.6604a.061.061 0 00-.0312-.0286zM8.02 15.3312c-1.1825 0-2.1569-1.0857-2.1569-2.419 0-1.3332.9555-2.4189 2.157-2.4189 1.2108 0 2.1757 1.0952 2.1568 2.419 0 1.3332-.9555 2.4189-2.1569 2.4189zm7.9748 0c-1.1825 0-2.1569-1.0857-2.1569-2.419 0-1.3332.9554-2.4189 2.1569-2.4189 1.2108 0 2.1757 1.0952 2.1568 2.419 0 1.3332-.946 2.4189-2.1568 2.4189Z\"></path>";
let MARK_INTERCOM: const u8[:] = "<path fill=\"currentColor\" d=\"M21 0H3C1.343 0 0 1.343 0 3v18c0 1.658 1.343 3 3 3h18c1.658 0 3-1.342 3-3V3c0-1.657-1.342-3-3-3zm-5.801 4.399c0-.44.36-.8.802-.8.44 0 .8.36.8.8v10.688c0 .442-.36.801-.8.801-.443 0-.802-.359-.802-.801V4.399zM11.2 3.994c0-.44.357-.799.8-.799s.8.359.8.799v11.602c0 .44-.357.8-.8.8s-.8-.36-.8-.8V3.994zm-4 .405c0-.44.359-.8.799-.8.443 0 .802.36.802.8v10.688c0 .442-.36.801-.802.801-.44 0-.799-.359-.799-.801V4.399zM3.199 6c0-.442.36-.8.802-.8.44 0 .799.358.799.8v7.195c0 .441-.359.8-.799.8-.443 0-.802-.36-.802-.8V6zM20.52 18.202c-.123.105-3.086 2.593-8.52 2.593-5.433 0-8.397-2.486-8.521-2.593-.335-.288-.375-.792-.086-1.128.285-.334.79-.375 1.125-.09.047.041 2.693 2.211 7.481 2.211 4.848 0 7.456-2.186 7.479-2.207.334-.289.839-.25 1.128.086.289.336.25.84-.086 1.128zm.281-5.007c0 .441-.36.8-.801.8-.441 0-.801-.36-.801-.8V6c0-.442.361-.8.801-.8.441 0 .801.357.801.8v7.195z\"></path>";
let MARK_CALENDLY: const u8[:] = "<path fill=\"currentColor\" d=\"M19.655 14.262c.281 0 .557.023.828.064 0 .005-.005.01-.005.014-.105.267-.234.534-.381.786l-1.219 2.106c-1.112 1.936-3.177 3.127-5.411 3.127h-2.432c-2.23 0-4.294-1.191-5.412-3.127l-1.218-2.106a6.251 6.251 0 0 1 0-6.252l1.218-2.106C6.736 4.832 8.8 3.641 11.035 3.641h2.432c2.23 0 4.294 1.191 5.411 3.127l1.219 2.106c.147.252.271.519.381.786 0 .004.005.009.005.014-.267.041-.543.064-.828.064-1.816 0-2.501-.607-3.291-1.306-.764-.676-1.711-1.517-3.44-1.517h-1.029c-1.251 0-2.387.455-3.2 1.278-.796.805-1.233 1.904-1.233 3.099v1.411c0 1.196.437 2.295 1.233 3.099.813.823 1.949 1.278 3.2 1.278h1.034c1.729 0 2.676-.841 3.439-1.517.791-.703 1.471-1.306 3.287-1.301Z\"></path>";
let MARK_TYPEFORM: const u8[:] = "<path fill=\"currentColor\" d=\"M3.2 7.5H0v1.8h2.2v7.2h2V9.3h2.2V7.5H3.2zm14.6 1.9c-2.3 0-3.9 1.6-3.9 3.8s1.6 3.8 3.9 3.8 3.9-1.6 3.9-3.8-1.6-3.8-3.9-3.8zm0 5.9c-1.2 0-2-.9-2-2.1s.8-2.1 2-2.1 2 .9 2 2.1-.8 2.1-2 2.1zm-8.3-5.9c-2.2 0-3.7 1.6-3.7 3.8s1.5 3.8 3.8 3.8c1.5 0 2.7-.7 3.3-1.8l-1.6-.9c-.3.6-.9 1-1.7 1-1 0-1.8-.6-1.9-1.6h5.3v-.6c0-2.2-1.4-3.7-3.5-3.7zm-1.8 3c.2-.9.8-1.4 1.8-1.4.9 0 1.6.5 1.7 1.4H7.7z\"></path>";
let MARK_DROPBOX: const u8[:] = "<path fill=\"currentColor\" d=\"M6 1.807L0 5.629l6 3.822 6.001-3.822L6 1.807zM18 1.807l-6 3.822 6 3.822 6-3.822-6-3.822zM0 13.274l6 3.822 6.001-3.822L6 9.452l-6 3.822zM18 9.452l-6 3.822 6 3.822 6-3.822-6-3.822zM6 18.371l6.001 3.822 6-3.822-6-3.822L6 18.371z\"></path>";
let MARK_MIXPANEL: const u8[:] = "<path fill=\"currentColor\" d=\"M6.967 9.996h3.053c-.763-.477-1.048-1.145-1.431-2.384L7.443 3.366C6.919 1.458 6.49.551 4.39.551H.004v1.145h.621c1.286 0 1.431.477 1.814 1.908L3.44 7.326c.524 1.814 1.337 2.67 3.53 2.67h-.003Zm7.06 0h3.053c2.194 0 2.956-.86 3.484-2.67l1.001-3.722c.382-1.431.57-1.908 1.814-1.908H24V.551h-4.34c-2.146 0-2.576.86-3.053 2.815l-1.145 4.246c-.384 1.286-.673 1.907-1.435 2.384Zm-4.007 4.008h4.007V9.996H10.02v4.008ZM0 23.449h4.39c2.1 0 2.529-.907 3.053-2.815l1.146-4.246c.383-1.239.668-1.907 1.431-2.384H6.967c-2.194 0-3.007.86-3.531 2.67l-1.001 3.722c-.383 1.431-.524 1.907-1.814 1.907H0v1.146Zm19.65 0h4.343v-1.146h-.622c-1.239 0-1.431-.476-1.814-1.907l-1.001-3.722c-.524-1.814-1.286-2.67-3.483-2.67h-3.046c.762.477 1.041 1.098 1.424 2.384l1.145 4.246c.477 1.955.907 2.815 3.054 2.815Z\"></path>";
let MARK_MAKE: const u8[:] = "<path fill=\"currentColor\" d=\"M13.38 3.498c-.27 0-.511.19-.566.465L9.85 18.986a.578.578 0 0 0 .453.678l4.095.826a.58.58 0 0 0 .682-.455l2.963-15.021a.578.578 0 0 0-.453-.678l-4.096-.826a.589.589 0 0 0-.113-.012zm-5.876.098a.576.576 0 0 0-.516.318L.062 17.697a.575.575 0 0 0 .256.774l3.733 1.877a.578.578 0 0 0 .775-.258l6.926-13.781a.577.577 0 0 0-.256-.776L7.762 3.658a.571.571 0 0 0-.258-.062zm11.74.115a.576.576 0 0 0-.576.576v15.426c0 .318.258.578.576.578h4.178a.58.58 0 0 0 .578-.578V4.287a.578.578 0 0 0-.578-.576Z\"></path>";
let MARK_MIRO: const u8[:] = "<path fill=\"currentColor\" d=\"M17.392 3H14.55l2.63 4.8L11.79 3H8.95l2.68 5.6L6.2 3H3.35l2.89 7.2L3.35 21h2.85l5.43-10.2L8.95 21h2.84l5.39-11.2L14.55 21h2.84L21 9.4 17.392 3Z\"></path>";

enum IntegrationFilter {
    All,
    Connected,
    Available,
}

enum IntegrationCategory {
    Popular,
    Google,
    Communication,
}

struct IntegrationItem {
    id: const u8[:],
    name: const u8[:],
    description: const u8[:],
    category: IntegrationCategory,
    verified: bool,
    collapsed: bool,
}

struct State {
    id_str: const u8[:],
    workspace: const u8[:] = "Acme",
    active_nav: i64 = 3,
    sidebar_open: bool = true,
    filter: IntegrationFilter = IntegrationFilter.All,
    connected_mask: i64 = 1, // bit 0 = Slack connected by default (matches upstream!)
    expanded_mask: i64 = 0, // bit 0 = Popular, bit 2 = Communication
    selected_idx: i64 = -1, // -1=closed, 0..21=open inspector
    scope_mask: i64 = 7, // 3 OAuth scopes enabled for selected item
    request_open: bool = false,
    toast_code: i64 = 0,
    toast_item_idx: i64 = 0,
}

fn new(id: const u8[:] = "integrations") -> State {
    State { id_str: id }
}

fn filter_from_i64(v: i64) -> IntegrationFilter {
    if v == 1 { return IntegrationFilter.Connected; }
    if v == 2 { return IntegrationFilter.Available; }
    IntegrationFilter.All
}

fn filter_to_i64(f: IntegrationFilter) -> i64 {
    match f { All => 0, Connected => 1, Available => 2 }
}

fn filter_label(ui: kui_ui::Ui&, f: IntegrationFilter) -> const u8[:] {
    match f {
        All => kui::tr(ui, "All", "全部"),
        Connected => kui::tr(ui, "Connected", "已连接"),
        Available => kui::tr(ui, "Available", "可连接"),
    }
}

fn cat_from_i64(v: i64) -> IntegrationCategory {
    if v == 1 { return IntegrationCategory.Google; }
    if v == 2 { return IntegrationCategory.Communication; }
    IntegrationCategory.Popular
}

fn cat_to_i64(c: IntegrationCategory) -> i64 {
    match c { Popular => 0, Google => 1, Communication => 2 }
}

fn cat_title(ui: kui_ui::Ui&, c: IntegrationCategory) -> const u8[:] {
    match c {
        Popular => kui::tr(ui, "Popular", "常用推荐"),
        Google => "Google",
        Communication => kui::tr(ui, "Communication", "沟通与表单"),
    }
}

fn integration_at(idx: i64) -> IntegrationItem {
    if idx == 0 { return IntegrationItem { id: "slack", name: "Slack", description: "Get alerts in your channels and act on them without leaving the conversation.", category: IntegrationCategory.Popular, verified: true, collapsed: false }; }
    if idx == 1 { return IntegrationItem { id: "notion", name: "Notion", description: "Turn records into pages and keep project docs in sync both ways.", category: IntegrationCategory.Popular, verified: true, collapsed: false }; }
    if idx == 2 { return IntegrationItem { id: "linear", name: "Linear", description: "Create issues from customer feedback and track them to release.", category: IntegrationCategory.Popular, verified: true, collapsed: false }; }
    if idx == 3 { return IntegrationItem { id: "figma", name: "Figma", description: "Preview designs inline and link frames to the work they belong to.", category: IntegrationCategory.Popular, verified: true, collapsed: false }; }
    if idx == 4 { return IntegrationItem { id: "github", name: "GitHub", description: "Link pull requests and see deploy status next to every task.", category: IntegrationCategory.Popular, verified: true, collapsed: false }; }
    if idx == 5 { return IntegrationItem { id: "hubspot", name: "HubSpot", description: "Keep contacts, companies and deals matched across both tools.", category: IntegrationCategory.Popular, verified: true, collapsed: false }; }
    if idx == 6 { return IntegrationItem { id: "stripe", name: "Stripe", description: "Sync subscriptions, invoices and customer billing status automatically.", category: IntegrationCategory.Popular, verified: true, collapsed: true }; }
    if idx == 7 { return IntegrationItem { id: "zapier", name: "Zapier", description: "Trigger automated workflows across thousands of apps on any update.", category: IntegrationCategory.Popular, verified: true, collapsed: true }; }
    if idx == 8 { return IntegrationItem { id: "airtable", name: "Airtable", description: "Mirror structured bases and views into your workspace records.", category: IntegrationCategory.Popular, verified: false, collapsed: true }; }
    if idx == 9 { return IntegrationItem { id: "jira", name: "Jira", description: "Link engineering epics and sprint issues to customer feedback.", category: IntegrationCategory.Popular, verified: true, collapsed: true }; }
    if idx == 10 { return IntegrationItem { id: "google-drive", name: "Google Drive", description: "Pick files from Drive and preview them without downloading.", category: IntegrationCategory.Google, verified: false, collapsed: false }; }
    if idx == 11 { return IntegrationItem { id: "google-calendar", name: "Google Calendar", description: "See upcoming meetings with every contact in one timeline.", category: IntegrationCategory.Google, verified: false, collapsed: false }; }
    if idx == 12 { return IntegrationItem { id: "google-analytics", name: "Google Analytics", description: "Attribute signups to the campaigns and pages that brought them.", category: IntegrationCategory.Google, verified: false, collapsed: false }; }
    if idx == 13 { return IntegrationItem { id: "zoom", name: "Zoom", description: "Start meetings from any record and save the recording link.", category: IntegrationCategory.Communication, verified: false, collapsed: false }; }
    if idx == 14 { return IntegrationItem { id: "discord", name: "Discord", description: "Post updates to community channels when something ships.", category: IntegrationCategory.Communication, verified: false, collapsed: false }; }
    if idx == 15 { return IntegrationItem { id: "intercom", name: "Intercom", description: "See conversations next to the customer and reply from one place.", category: IntegrationCategory.Communication, verified: false, collapsed: false }; }
    if idx == 16 { return IntegrationItem { id: "calendly", name: "Calendly", description: "Log booked meetings and the answers people gave when booking.", category: IntegrationCategory.Communication, verified: false, collapsed: false }; }
    if idx == 17 { return IntegrationItem { id: "typeform", name: "Typeform", description: "Create records from form answers the moment they come in.", category: IntegrationCategory.Communication, verified: false, collapsed: false }; }
    if idx == 18 { return IntegrationItem { id: "dropbox", name: "Dropbox", description: "Attach files from Dropbox and keep shared folders linked.", category: IntegrationCategory.Communication, verified: false, collapsed: false }; }
    if idx == 19 { return IntegrationItem { id: "mixpanel", name: "Mixpanel", description: "Chart product cohorts and funnel conversion next to accounts.", category: IntegrationCategory.Communication, verified: false, collapsed: true }; }
    if idx == 20 { return IntegrationItem { id: "make", name: "Make", description: "Build multi-step webhook scenarios with visual branching.", category: IntegrationCategory.Communication, verified: false, collapsed: true }; }
    IntegrationItem { id: "miro", name: "Miro", description: "Embed collaborative boards and workshop canvases inline.", category: IntegrationCategory.Communication, verified: false, collapsed: true }
}

fn solid_tile(ui: kui_ui::Ui&, side: f32, bg: kgpui::Hsla, glyph: kui_ui::El) -> kui_ui::El {
    let rad: f32 = if side <= 22.0 { 6.0 } else { 8.0 };
    kui_ui::div(ui)
        .size(side)
        .flex_none()
        .rounded(rad)
        .bg(bg)
        .flex_row()
        .items_center()
        .justify_center()
        .child(glyph)
}

fn render_integration_logo(ui: kui_ui::Ui&, idx: i64, side: f32, p: kui::ProPalette) -> kui_ui::El {
    let compact = side <= 22.0;
    let g: f32 = if compact { 12.0 } else { 18.0 };
    let bg_g: f32 = if compact { 13.0 } else { 20.0 };
    let white = kui_ui::rgb(0xffffff);

    if idx == 0 { return kui::pro_app_tile(ui, "Slack", side); }
    if idx == 1 { return solid_tile(ui, side, p.card, kui::pro_svg(ui, MARK_NOTION, bg_g, 24.0, p.ink)); }
    if idx == 2 { return solid_tile(ui, side, kui_ui::rgb(0x5e6ad2), kui::pro_svg(ui, MARK_LINEAR, g, 24.0, white)); }
    if idx == 3 { return solid_tile(ui, side, p.card, kui::pro_svg(ui, MARK_FIGMA_COLOR, bg_g, 57.0, white)); }
    if idx == 4 { return solid_tile(ui, side, kui_ui::rgb(0x1f2328), kui::pro_svg(ui, MARK_GITHUB, g, 24.0, white)); }
    if idx == 5 { return solid_tile(ui, side, p.card, kui::pro_svg(ui, MARK_HUBSPOT, bg_g, 24.0, kui_ui::rgb(0xff7a59))); }
    if idx == 6 { return solid_tile(ui, side, kui_ui::rgb(0x635bff), kui::pro_svg(ui, MARK_STRIPE, g, 24.0, white)); }
    if idx == 7 { return solid_tile(ui, side, kui_ui::rgb(0xff4f00), kui::pro_svg(ui, MARK_ZAPIER, g, 24.0, white)); }
    if idx == 8 { return solid_tile(ui, side, p.card, kui::pro_svg(ui, MARK_AIRTABLE, bg_g, 24.0, kui_ui::rgb(0x18bfff))); }
    if idx == 9 { return kui::pro_app_tile(ui, "Jira", side); }
    if idx == 10 { return kui::pro_app_tile(ui, "Google Drive", side); }
    if idx == 11 { return kui::pro_app_tile(ui, "Google Calendar", side); }
    if idx == 12 { return solid_tile(ui, side, p.card, kui::pro_svg(ui, MARK_GOOGLE_ANALYTICS, bg_g, 24.0, kui_ui::rgb(0xe37400))); }
    if idx == 13 { return solid_tile(ui, side, kui_ui::rgb(0x0b5cff), kui::pro_svg(ui, MARK_ZOOM, g, 24.0, white)); }
    if idx == 14 { return solid_tile(ui, side, kui_ui::rgb(0x5865f2), kui::pro_svg(ui, MARK_DISCORD, g, 24.0, white)); }
    if idx == 15 { return solid_tile(ui, side, kui_ui::rgb(0x1f8ded), kui::pro_svg(ui, MARK_INTERCOM, g, 24.0, white)); }
    if idx == 16 { return solid_tile(ui, side, kui_ui::rgb(0x006bff), kui::pro_svg(ui, MARK_CALENDLY, g, 24.0, white)); }
    if idx == 17 { return solid_tile(ui, side, kui_ui::rgb(0x262627), kui::pro_svg(ui, MARK_TYPEFORM, g, 24.0, white)); }
    if idx == 18 { return solid_tile(ui, side, p.card, kui::pro_svg(ui, MARK_DROPBOX, bg_g, 24.0, kui_ui::rgb(0x0061ff))); }
    if idx == 19 { return solid_tile(ui, side, kui_ui::rgb(0x7856ff), kui::pro_svg(ui, MARK_MIXPANEL, g, 24.0, white)); }
    if idx == 20 { return solid_tile(ui, side, kui_ui::rgb(0x6d00cc), kui::pro_svg(ui, MARK_MAKE, g, 24.0, white)); }
    solid_tile(ui, side, kui_ui::rgb(0xfddd35), kui::pro_svg(ui, MARK_MIRO, g, 24.0, kui_ui::rgb(0x171717)))
}

fn filter_matches(f: IntegrationFilter, connected: bool) -> bool {
    match f {
        All => true,
        Connected => connected,
        Available => !connected,
    }
}

fn render_row(st: State&, ui: kui_ui::Ui&, root_id: u64, idx: i64, p: kui::ProPalette) -> kui_ui::El {
    let item = integration_at(idx);
    let conn_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "conn"), idx);
    let row_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "row"), idx);
    if ui.was_clicked(conn_eid) {
        st.connected_mask = st.connected_mask ^ (1 << idx);
        let now_conn = ((st.connected_mask >> idx) & 1) != 0;
        st.toast_code = if now_conn { 1 } else { 2 };
        st.toast_item_idx = idx;
    } else if ui.was_clicked(row_eid) {
        st.selected_idx = idx;
    }

    let connected = ((st.connected_mask >> idx) & 1) != 0;
    let is_sel = st.selected_idx == idx;

    var cbtn = kui_ui::div(ui)
        .id_u64(conn_eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .size(28.0)
        .flex_none()
        .rounded(8.0)
        .bg(if connected { p.primary } else { p.card })
        .hover_bg(if connected { p.primary.opacity(0.88) } else { p.hover })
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
    if !connected { cbtn = cbtn.border_1().border_color(p.line); }

    var name_row = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(5.0)
        .min_w(0.0)
        .child(kui_ui::text_el(ui, item.name).truncate().text_size(14.0).font_medium().text_color(p.ink));
    if item.verified {
        name_row = name_row.child(kui::pro_svg(ui, ICON_VERIFIED_BADGE, 14.0, 24.0, p.faint));
    }

    kui_ui::div(ui)
        .id_u64(row_eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .flex_1()
        .min_w(260.0)
        .h(58.0)
        .px_pad(10.0)
        .rounded(12.0)
        .bg(if is_sel { p.select } else { kgpui::transparent_black() })
        .hover_bg(if is_sel { p.select } else { p.subtle })
        .flex_row()
        .items_center()
        .gap(12.0)
        .cursor_pointer()
        .child(render_integration_logo(ui, idx, 30.0, p))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .gap(2.0)
                .child(name_row)
                .child(kui_ui::text_el(ui, item.description).truncate().text_size(12.5).text_color(p.muted)),
        )
        .child(cbtn)
}

fn render_inspector(st: State&, ui: kui_ui::Ui&, p: kui::ProPalette) -> kui_ui::El {
    let idx = st.selected_idx;
    let item = integration_at(idx);
    var connected = ((st.connected_mask >> idx) & 1) != 0;

    let close_btn, close_hit = kui::pro_icon_btn(
        ui,
        str(st.id_str, "-insp-close"),
        kui::ProIcon.Close,
        kui::tr(ui, "Close", "关闭"),
        26.0,
        false,
    );
    if close_hit { st.selected_idx = -1; }

    let conn_sw, conn_sw_hit = kui::pro_switch(ui, str(st.id_str, "-insp-sw"), connected, item.name);
    if conn_sw_hit {
        if connected {
            st.connected_mask = st.connected_mask | (1 << idx);
            st.toast_code = 1;
        } else {
            st.connected_mask = st.connected_mask & ~(1 << idx);
            st.toast_code = 2;
        }
        st.toast_item_idx = idx;
    }

    let ping_btn, ping_hit = kui::pro_btn_icon(
        ui,
        str(st.id_str, "-ping-wh"),
        kui::ProIcon.Refresh,
        kui::tr(ui, "Ping", "测试"),
        kui::ProBtnStyle.Secondary,
        26.0,
    );
    if ping_hit { st.toast_code = 3; }

    let act_lbl: u8[>..] = if connected {
        str(kui::tr(ui, "Disconnect ", "断开连接 "), item.name)
    } else {
        str(kui::tr(ui, "Connect ", "立即连接 "), item.name)
    };
    let action_btn, action_hit = kui::pro_btn_icon(
        ui,
        str(st.id_str, "-insp-act"),
        if connected { kui::ProIcon.Close } else { kui::ProIcon.Plus },
        act_lbl,
        if connected { kui::ProBtnStyle.Danger } else { kui::ProBtnStyle.Primary },
        32.0,
    );
    if action_hit {
        st.connected_mask = st.connected_mask ^ (1 << idx);
        connected = !connected;
        st.toast_code = if connected { 1 } else { 2 };
        st.toast_item_idx = idx;
    }

    var sc0 = (st.scope_mask & 1) != 0;
    var sc1 = ((st.scope_mask >> 1) & 1) != 0;
    var sc2 = ((st.scope_mask >> 2) & 1) != 0;
    let sw0, hit0 = kui::pro_switch(ui, str(st.id_str, "-sc0"), sc0, "scope0");
    let sw1, hit1 = kui::pro_switch(ui, str(st.id_str, "-sc1"), sc1, "scope1");
    let sw2, hit2 = kui::pro_switch(ui, str(st.id_str, "-sc2"), sc2, "scope2");
    if hit0 { st.scope_mask = if sc0 { st.scope_mask | 1 } else { st.scope_mask & ~1 }; }
    if hit1 { st.scope_mask = if sc1 { st.scope_mask | 2 } else { st.scope_mask & ~2 }; }
    if hit2 { st.scope_mask = if sc2 { st.scope_mask | 4 } else { st.scope_mask & ~4 }; }

    var enabled_sc: i64 = 0;
    if sc0 { enabled_sc += 1; }
    if sc1 { enabled_sc += 1; }
    if sc2 { enabled_sc += 1; }

    let k0 = if idx == 0 { "channels:read" } else { "records:read" };
    let d0: u8[>..] = if idx == 0 { str("List public and shared workspace channels") } else { str("Read linked ", item.name, " items and metadata in chat") };
    let k1 = if idx == 0 { "chat:write" } else { "records:write" };
    let d1: u8[>..] = if idx == 0 { str("Post interactive alerts and thread replies") } else { str("Create and update ", item.name, " actions from threads") };
    let k2 = if idx == 0 { "commands" } else { "webhooks:receive" };
    let d2: u8[>..] = if idx == 0 { str("Run slash actions directly from channels") } else { str("Deliver live ", item.name, " activity events") };

    var name_h = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(kui_ui::text_el(ui, item.name).text_size(14.5).font_semibold().text_color(p.strong).truncate());
    if item.verified {
        name_h = name_h.child(kui::pro_svg(ui, ICON_VERIFIED_BADGE, 14.0, 24.0, p.blue));
    }

    kui_ui::div(ui)
        .w(332.0)
        .flex_none()
        .h_full()
        .min_h(0.0)
        .bg(p.panel)
        .border_l_1()
        .border_color(p.line)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .h(46.0)
                .px_pad(14.0)
                .flex_none()
                .border_b_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_between()
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(7.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Grid, 15.0, p.muted))
                        .child(kui_ui::text_el(ui, item.name).text_size(13.0).font_medium().text_color(p.ink)),
                )
                .child(close_btn),
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_h(0.0)
                .overflow_y_scroll()
                .p(12.0)
                .flex_col()
                .gap(13.0)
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
                                .child(render_integration_logo(ui, idx, 36.0, p))
                                .child(
                                    kui_ui::div(ui)
                                        .flex_1()
                                        .min_w(0.0)
                                        .flex_col()
                                        .gap(2.0)
                                        .child(name_h)
                                        .child(kui_ui::text_el(ui, cat_title(ui, item.category)).text_size(12.0).text_color(p.muted)),
                                )
                                .child(kui::pro_badge(
                                    ui,
                                    if connected { kui::tr(ui, "Connected", "已连接") } else { kui::tr(ui, "Available", "未连接") },
                                    if connected { kui::ProTone.Green } else { kui::ProTone.Neutral },
                                    connected,
                                )),
                        )
                        .child(kui_ui::text_el(ui, item.description).text_size(12.5).text_color(p.text)),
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
                                .min_w(0.0)
                                .flex_col()
                                .gap(2.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Workspace connection", "工作区连接开关")).text_size(13.0).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, if connected { "alex@acme.ai" } else { kui::tr(ui, "Authorize OAuth 2.0 access", "使用 OAuth 2.0 授权访问") }).text_size(11.5).text_color(p.muted)),
                        )
                        .child(conn_sw),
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
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Webhook & sync status", "Webhook 与同步状态")).text_size(12.0).font_medium().text_color(p.ink))
                                .child(ping_btn),
                        )
                        .child(
                            kui_ui::text_el(
                                ui,
                                if connected { "Synced 2m ago · Webhook 99.98%" } else { kui::tr(ui, "No active webhook deliveries", "连接后自动开启实时同步") },
                            )
                            .text_size(12.0)
                            .text_color(p.muted),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .justify_between()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Permissions & scopes", "权限范围")).text_size(11.5).font_medium().text_color(p.muted))
                                .child(kui_ui::text_el(ui, str(enabled_sc, "/3")).text_size(11.0).text_color(p.faint)),
                        )
                        .child(kui::pro_spring_bar(ui, enabled_sc / 3.0, if connected { p.green } else { p.blue }, 4.0))
                        .child(render_scope_card(ui, k0, d0, sw0, p))
                        .child(render_scope_card(ui, k1, d1, sw1, p))
                        .child(render_scope_card(ui, k2, d2, sw2, p)),
                )
                .child(action_btn),
        )
}

fn render_scope_card(ui: kui_ui::Ui&, key: const u8[:], desc: const u8[:], sw: kui_ui::El, p: kui::ProPalette) -> kui_ui::El {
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
                .min_w(0.0)
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, key).text_size(12.5).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, desc).text_size(11.5).text_color(p.muted)),
        )
        .child(sw)
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let root_id = kui_ui::eid_hash(st.id_str);

    // Filter tabs: All | Connected | Available
    var tabs_el = kui_ui::div(ui).flex_row().items_center().gap(4.0);
    for fi in 0..3 {
        let f_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "int-tab"), fi);
        if ui.was_clicked(f_eid) { st.filter = filter_from_i64(fi); }
        let act = filter_to_i64(st.filter) == fi;
        var tab = kui_ui::div(ui)
            .id_u64(f_eid)
            .role(kgpui::Role.Tab)
            .tab_index(0)
            .h(28.0)
            .px_pad(10.0)
            .rounded(7.0)
            .bg(if act { p.chip } else { kgpui::transparent_black() })
            .hover_bg(if act { p.chip } else { p.hover })
            .flex_row()
            .items_center()
            .cursor_pointer()
            .child(kui_ui::text_el(ui, filter_label(ui, filter_from_i64(fi))).text_size(13.0).text_color(if act { p.ink } else { p.text }).whitespace_nowrap());
        if act { tab = tab.border_1().border_color(p.line); }
        tabs_el = tabs_el.child(tab);
    }

    let req_btn, req_hit = kui::pro_btn_icon(
        ui,
        str(st.id_str, "-req-btn"),
        kui::ProIcon.Plus,
        kui::tr(ui, "Request", "申请集成"),
        kui::ProBtnStyle.Primary,
        28.0,
    );
    if req_hit { st.request_open = !st.request_open; }

    var req_card = kui_ui::div(ui);
    if st.request_open {
        let cancel_btn, cancel_hit = kui::pro_btn(ui, str(st.id_str, "-req-cancel"), kui::tr(ui, "Cancel", "取消"), kui::ProBtnStyle.Ghost, 26.0);
        let send_btn, send_hit = kui::pro_btn(ui, str(st.id_str, "-req-send"), kui::tr(ui, "Send request", "提交申请"), kui::ProBtnStyle.Primary, 26.0);
        if cancel_hit { st.request_open = false; }
        if send_hit { st.request_open = false; st.toast_code = 4; }
        req_card = kui_ui::div(ui)
            .mt(10.0)
            .p(14.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .flex_col()
            .gap(8.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Request an integration", "申请新集成")).text_size(13.0).font_medium().text_color(p.ink))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Tell us which tool your team wants to connect next.", "告诉我们您的团队希望接入哪款工具。")).text_size(12.5).text_color(p.muted))
            .child(
                kui_ui::div(ui)
                    .h(30.0)
                    .px_pad(10.0)
                    .rounded(7.0)
                    .bg(p.panel)
                    .border_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "App name or URL (e.g. Snowflake, Sentry…)", "应用名称或网址")).text_size(12.5).text_color(p.faint)),
            )
            .child(kui_ui::div(ui).flex_row().justify_end().gap(6.0).child(cancel_btn).child(send_btn));
    }

    // Sections: Popular, Google, Communication
    let allow_collapse = match st.filter { All => true, _ => false };
    var sections = kui_ui::div(ui).flex_col();
    var any_shown = false;

    for ci in 0..3 {
        let cat = cat_from_i64(ci);
        let expanded = ((st.expanded_mask >> ci) & 1) != 0 || !allow_collapse;
        var vis_grid = kui_ui::div(ui).mt(10.0).flex_row().flex_wrap().gap(10.0);
        var cat_vis: i64 = 0;
        var cat_hidden: i64 = 0;

        for idx in 0..22 {
            let item = integration_at(idx);
            if cat_to_i64(item.category) == ci {
                let conn = ((st.connected_mask >> idx) & 1) != 0;
                if filter_matches(st.filter, conn) {
                    if allow_collapse && item.collapsed && !expanded {
                        cat_hidden += 1;
                    } else {
                        vis_grid = vis_grid.child(render_row(st, ui, root_id, idx, p));
                        cat_vis += 1;
                    }
                }
            }
        }

        if cat_vis > 0 || cat_hidden > 0 {
            let mt_px: f32 = if !any_shown { 26.0 } else { 32.0 };
            any_shown = true;
            var sec = kui_ui::div(ui)
                .mt(mt_px)
                .flex_col()
                .child(kui_ui::text_el(ui, cat_title(ui, cat)).text_size(15.0).font_medium().text_color(p.ink))
                .child(vis_grid);

            if allow_collapse && (ci == 0 || ci == 2) {
                let tog_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "cat-more"), ci);
                if ui.was_clicked(tog_eid) {
                    st.expanded_mask = st.expanded_mask ^ (1 << ci);
                }
                if !expanded && cat_hidden > 0 {
                    let sum_lbl = if ci == 0 {
                        str("Stripe, Zapier and 2 ", kui::tr(ui, "more", "项更多"))
                    } else {
                        str("Mixpanel, Make and 1 ", kui::tr(ui, "more", "项更多"))
                    };
                    let p0 = if ci == 0 { 6 } else { 19 };
                    let p1 = if ci == 0 { 7 } else { 20 };
                    let p2 = if ci == 0 { 8 } else { 21 };
                    sec = sec.child(
                        kui_ui::div(ui)
                            .mt(8.0)
                            .flex_row()
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(tog_eid)
                                    .role(kgpui::Role.Button)
                                    .tab_index(0)
                                    .py_pad(4.0)
                                    .pl(4.0)
                                    .pr(8.0)
                                    .rounded(10.0)
                                    .hover_bg(p.chip)
                                    .flex_row()
                                    .items_center()
                                    .gap(10.0)
                                    .cursor_pointer()
                                    .child(
                                        kui_ui::div(ui)
                                            .p(3.0)
                                            .rounded(9.0)
                                            .bg(p.card)
                                            .border_1()
                                            .border_color(p.line)
                                            .flex_row()
                                            .items_center()
                                            .gap(3.0)
                                            .child(render_integration_logo(ui, p0, 20.0, p))
                                            .child(render_integration_logo(ui, p1, 20.0, p))
                                            .child(render_integration_logo(ui, p2, 20.0, p)),
                                    )
                                    .child(kui_ui::text_el(ui, sum_lbl).text_size(13.0).text_color(p.text))
                                    .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 14.0, p.faint)),
                            ),
                    );
                } else if expanded {
                    sec = sec.child(
                        kui_ui::div(ui)
                            .mt(8.0)
                            .flex_row()
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(tog_eid)
                                    .role(kgpui::Role.Button)
                                    .tab_index(0)
                                    .h(28.0)
                                    .px_pad(8.0)
                                    .rounded(8.0)
                                    .hover_bg(p.chip)
                                    .flex_row()
                                    .items_center()
                                    .gap(5.0)
                                    .cursor_pointer()
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Show fewer", "收起更多")).text_size(12.5).text_color(p.muted))
                                    .child(kui::pro_icon(ui, kui::ProIcon.ChevronUp, 13.0, p.faint)),
                            ),
                    );
                }
            }
            sections = sections.child(sec);
        }
    }

    if !any_shown {
        sections = sections.child(
            kui_ui::div(ui)
                .mt(24.0)
                .child(kui::pro_empty_state(
                    ui,
                    kui::ProIcon.Search,
                    kui::tr(ui, "No matching integrations", "未找到匹配的集成"),
                    kui::tr(ui, "Switch tabs or connect an app from the catalog.", "切换筛选标签或连接可用集成应用。"),
                )),
        );
    }

    var inner = kui_ui::div(ui)
        .w_full()
        .max_w(980.0)
        .px_pad(28.0)
        .pt(32.0)
        .pb(48.0)
        .flex_col();

    if st.toast_code > 0 {
        let t_item = integration_at(st.toast_item_idx);
        let msg: u8[>..] = if st.toast_code == 1 {
            str(kui::tr(ui, "Connected ", "已连接 "), t_item.name)
        } else if st.toast_code == 2 {
            str(kui::tr(ui, "Disconnected ", "已断开 "), t_item.name)
        } else if st.toast_code == 3 {
            str(kui::tr(ui, "Webhook ping 200 OK (42ms)", "Webhook 响应正常 (42ms)"))
        } else {
            str(kui::tr(ui, "Integration request submitted", "已提交集成申请"))
        };
        inner = inner.child(kui_ui::div(ui).mb(10.0).child(kui::pro_toast_banner(ui, msg, p.green_ink)));
    }

    inner = inner
        .child(kui_ui::text_el(ui, kui::tr(ui, "Integrations", "集成")).text_size(22.0).font_medium().text_color(p.strong))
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
            .text_color(p.text),
        )
        .child(
            kui_ui::div(ui)
                .mt(20.0)
                .py_pad(6.0)
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(12.0)
                .child(tabs_el)
                .child(req_btn),
        )
        .child(req_card)
        .child(sections);

    let scroll_col = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .h_full()
        .min_h(0.0)
        .bg(p.panel)
        .overflow_y_scroll()
        .flex_col()
        .items_center()
        .child(inner);

    var page = kui_ui::div(ui).size_full().min_h(0.0).flex_row().child(scroll_col);
    if st.selected_idx >= 0 && st.selected_idx < 22 {
        page = page.child(render_inspector(st, ui, p));
    }

    let navs: kui::ShellNavItem[6] = [
        kui::ShellNavItem { id: "new-chat", label: kui::tr(ui, "New chat", "新建对话"), icon: kui::ProIcon.NewChat, badge: "" },
        kui::ShellNavItem { id: "search", label: kui::tr(ui, "Search", "搜索"), icon: kui::ProIcon.Search, badge: "" },
        kui::ShellNavItem { id: "folders", label: kui::tr(ui, "Folders", "文件夹"), icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "integrations", label: kui::tr(ui, "Integrations", "集成"), icon: kui::ProIcon.Grid, badge: "22" },
        kui::ShellNavItem { id: "activity", label: kui::tr(ui, "Activity", "动态"), icon: kui::ProIcon.Activity, badge: "" },
        kui::ShellNavItem { id: "settings", label: kui::tr(ui, "Settings", "设置"), icon: kui::ProIcon.Settings, badge: "" },
    ];

    let shell, next_nav = kui::render_app_shell(
        ui,
        str(st.id_str, "-shell"),
        st.workspace,
        navs,
        st.active_nav,
        st.sidebar_open,
        page,
        false,
    );
    if next_nav != st.active_nav { st.active_nav = next_nav; }
    shell
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo-integrations-state");
    let s1 = kui_ui::eid_child(sid, "s1");
    let s2 = kui_ui::eid_child(sid, "s2");
    let s3 = kui_ui::eid_child(sid, "s3");
    let s4 = kui_ui::eid_child(sid, "s4");
    let s5 = kui_ui::eid_child(sid, "s5");
    var st = new("integrations-demo");
    if ui.state_of(sid).initialized {
        st.active_nav = ui.state_of(sid).int_val;
        st.sidebar_open = ui.state_of(sid).bool_val;
        st.filter = filter_from_i64(ui.state_of(s1).int_val);
        st.request_open = ui.state_of(s1).bool_val;
        st.connected_mask = ui.state_of(s2).int_val;
        st.expanded_mask = ui.state_of(s3).int_val;
        st.selected_idx = ui.state_of(s4).int_val;
        st.scope_mask = ui.state_of(s5).int_val;
        st.toast_code = ui.state_of(s2).float_val as i64;
        st.toast_item_idx = ui.state_of(s3).float_val as i64;
    } else {
        st.active_nav = 3;
        st.sidebar_open = true;
        st.connected_mask = 1;
        st.selected_idx = -1;
        st.scope_mask = 7;
    }
    let el = st.render(ui);
    { let r .= ui.state_of(sid); r.initialized = true; r.int_val = st.active_nav; r.bool_val = st.sidebar_open; }
    { let r .= ui.state_of(s1); r.int_val = filter_to_i64(st.filter); r.bool_val = st.request_open; }
    { let r .= ui.state_of(s2); r.int_val = st.connected_mask; r.float_val = st.toast_code; }
    { let r .= ui.state_of(s3); r.int_val = st.expanded_mask; r.float_val = st.toast_item_idx; }
    { ui.state_of(s4).int_val = st.selected_idx; }
    { ui.state_of(s5).int_val = st.scope_mask; }
    el
}
