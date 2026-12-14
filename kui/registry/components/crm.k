// Crm — Company & Pipeline CRM workspace with saved-view breadcrumb menu, open view tabs
// (Company CRM, Deals, Contacts, Renewals), KPI rollup metrics, stage filter pills, live search,
// Table / Pipeline board mode switcher, row selection & bulk bar, inline stage picker, and
// right-hand Account & Deal Inspector with live activity notes inside AppShell.
// Source-to-source pure-K port of KUI registry/src/components/crm.rs.

namespace kui_crm;

import std;
import math;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

let ICON_NEW_VIEW: const u8[:] = "<path d=\"M4 12.0005L4 14.5446C4 17.7896 4 19.4122 4.88607 20.5111C5.06508 20.7331 5.26731 20.9354 5.48933 21.1144C6.58831 22.0005 8.21082 22.0005 11.4558 22.0005C12.1614 22.0005 12.5141 22.0005 12.8372 21.8865C12.9044 21.8627 12.9702 21.8355 13.0345 21.8047C13.3436 21.6569 13.593 21.4075 14.0919 20.9086L18.8284 16.172C19.4065 15.594 19.6955 15.3049 19.8478 14.9374C20 14.5699 20 14.1611 20 13.3436V10.0005C20 6.22922 20 4.34361 18.8284 3.17203C17.7693 2.11287 16.1265 2.01125 13.0345 2.0015M13 21.5005V21.0005C13 18.172 13 16.7578 13.8787 15.8791C14.7574 15.0005 16.1716 15.0005 19 15.0005H19.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M12 5.99954H4M8 1.99954V9.99954\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
let ICON_ALL_VIEWS: const u8[:] = "<path d=\"M3.88884 9.66294C4.39329 10 5.09552 10 6.49998 10C7.90445 10 8.60668 10 9.11113 9.66294C9.32951 9.51702 9.51701 9.32952 9.66292 9.11114C9.99998 8.60669 9.99998 7.90446 9.99998 6.5C9.99998 5.09554 9.99998 4.39331 9.66292 3.88886C9.51701 3.67048 9.32951 3.48298 9.11113 3.33706C8.60668 3 7.90445 3 6.49998 3C5.09552 3 4.39329 3 3.88884 3.33706C3.67046 3.48298 3.48296 3.67048 3.33705 3.88886C2.99998 4.39331 2.99998 5.09554 2.99998 6.5C2.99998 7.90446 2.99998 8.60669 3.33705 9.11114C3.48296 9.32952 3.67046 9.51702 3.88884 9.66294Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M14.8888 9.66294C15.3933 10 16.0955 10 17.5 10C18.9044 10 19.6067 10 20.1111 9.66294C20.3295 9.51702 20.517 9.32952 20.6629 9.11114C21 8.60669 21 7.90446 21 6.5C21 5.09554 21 4.39331 20.6629 3.88886C20.517 3.67048 20.3295 3.48298 20.1111 3.33706C19.6067 3 18.9044 3 17.5 3C16.0955 3 15.3933 3 14.8888 3.33706C14.6705 3.48298 14.483 3.67048 14.337 3.88886C14 4.39331 14 5.09554 14 6.5C14 7.90446 14 8.60669 14.337 9.11114C14.483 9.32952 14.6705 9.51702 14.8888 9.66294Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M3.88884 20.6629C4.39329 21 5.09552 21 6.49998 21C7.90445 21 8.60668 21 9.11113 20.6629C9.32951 20.517 9.51701 20.3295 9.66292 20.1111C9.99998 19.6067 9.99998 18.9045 9.99998 17.5C9.99998 16.0955 9.99998 15.3933 9.66292 14.8889C9.51701 14.6705 9.32951 14.483 9.11113 14.3371C8.60668 14 7.90445 14 6.49998 14C5.09552 14 4.39329 14 3.88884 14.3371C3.67046 14.483 3.48296 14.6705 3.33705 14.8889C2.99998 15.3933 2.99998 16.0955 2.99998 17.5C2.99998 18.9045 2.99998 19.6067 3.33705 20.1111C3.48296 20.3295 3.67046 20.517 3.88884 20.6629Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M14.8888 20.6629C15.3933 21 16.0955 21 17.5 21C18.9044 21 19.6067 21 20.1111 20.6629C20.3295 20.517 20.517 20.3295 20.6629 20.1111C21 19.6067 21 18.9045 21 17.5C21 16.0955 21 15.3933 20.6629 14.8889C20.517 14.6705 20.3295 14.483 20.1111 14.3371C19.6067 14 18.9044 14 17.5 14C16.0955 14 15.3933 14 14.8888 14.3371C14.6705 14.483 14.483 14.6705 14.337 14.8889C14 15.3933 14 16.0955 14 17.5C14 18.9045 14 19.6067 14.337 20.1111C14.483 20.3295 14.6705 20.517 14.8888 20.6629Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
let ICON_COL_TEXT: const u8[:] = "<path d=\"M3 3H21M3 9H11M3 15H21M3 21H11\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
let ICON_COL_TAG: const u8[:] = "<circle cx=\"17.5\" cy=\"6.5\" r=\"1.5\" stroke=\"currentColor\" stroke-width=\"1.9\"/><path d=\"M2.77423 11.1439C1.77108 12.2643 1.7495 13.9546 2.67016 15.1437C4.49711 17.5033 6.49674 19.5029 8.85633 21.3298C10.0454 22.2505 11.7357 22.2289 12.8561 21.2258C15.8979 18.5022 18.6835 15.6559 21.3719 12.5279C21.6377 12.2187 21.8039 11.8397 21.8412 11.4336C22.0062 9.63798 22.3452 4.46467 20.9403 3.05974C19.5353 1.65481 14.362 1.99377 12.5664 2.15876C12.1603 2.19608 11.7813 2.36233 11.472 2.62811C8.34412 5.31646 5.49781 8.10211 2.77423 11.1439Z\" stroke=\"currentColor\" stroke-width=\"1.9\"/><path d=\"M7.00002 14.0002L10 17.0002\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
let ICON_COL_STAGE: const u8[:] = "<path d=\"M12 21C15.7497 21 17.6246 21 18.9389 20.0451C19.3634 19.7367 19.7367 19.3634 20.0451 18.9389C21 17.6246 21 15.7497 21 12C21 8.25027 21 6.3754 20.0451 5.06107C19.7367 4.6366 19.3634 4.26331 18.9389 3.95491C17.6246 3 15.7497 3 12 3C8.25027 3 6.3754 3 5.06107 3.95491C4.6366 4.26331 4.26331 4.6366 3.95491 5.06107C3 6.3754 3 8.25027 3 12C3 15.7497 3 17.6246 3.95491 18.9389C4.26331 19.3634 4.6366 19.7367 5.06107 20.0451C6.3754 21 8.25027 21 12 21Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M12 7V11M17 7V17M7 7V14\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
let ICON_STAR_FILLED: const u8[:] = "<path fill=\"currentColor\" d=\"M13.7276 3.44418L15.4874 6.99288C15.7274 7.48687 16.3673 7.9607 16.9073 8.05143L20.0969 8.58575C22.1367 8.92853 22.6167 10.4206 21.1468 11.8925L18.6671 14.3927C18.2471 14.8161 18.0172 15.6327 18.1471 16.2175L18.8571 19.3125C19.417 21.7623 18.1271 22.71 15.9774 21.4296L12.9877 19.6452C12.4478 19.3226 11.5579 19.3226 11.0079 19.6452L8.01827 21.4296C5.8785 22.71 4.57865 21.7522 5.13859 19.3125L5.84851 16.2175C5.97849 15.6327 5.74852 14.8161 5.32856 14.3927L2.84884 11.8925C1.389 10.4206 1.85895 8.92853 3.89872 8.58575L7.08837 8.05143C7.61831 7.9607 8.25824 7.48687 8.49821 6.99288L10.258 3.44418C11.2179 1.51861 12.7777 1.51861 13.7276 3.44418Z\"/>";

let MARK_HUBSPOT: const u8[:] = "<path fill=\"currentColor\" d=\"M18.164 7.93V5.084a2.198 2.198 0 001.267-1.978v-.067A2.2 2.2 0 0017.238.845h-.067a2.2 2.2 0 00-2.193 2.193v.067a2.196 2.196 0 001.252 1.973l.013.006v2.852a6.22 6.22 0 00-2.969 1.31l.012-.01-7.828-6.095A2.497 2.497 0 104.3 4.656l-.012.006 7.697 5.991a6.176 6.176 0 00-1.038 3.446c0 1.343.425 2.588 1.147 3.607l-.013-.02-2.342 2.343a1.968 1.968 0 00-.58-.095h-.002a2.033 2.033 0 102.033 2.033 1.978 1.978 0 00-.1-.595l.005.014 2.317-2.317a6.247 6.247 0 104.782-11.134l-.036-.005zm-.964 9.378a3.206 3.206 0 113.215-3.207v.002a3.206 3.206 0 01-3.207 3.207z\"/>";
let MARK_STRIPE: const u8[:] = "<path fill=\"currentColor\" d=\"M13.976 9.15c-2.172-.806-3.356-1.426-3.356-2.409 0-.831.683-1.305 1.901-1.305 2.227 0 4.515.858 6.09 1.631l.89-5.494C18.252.975 15.697 0 12.165 0 9.667 0 7.589.654 6.104 1.872 4.56 3.147 3.757 4.992 3.757 7.218c0 4.039 2.467 5.76 6.476 7.219 2.585.92 3.445 1.574 3.445 2.583 0 .98-.84 1.545-2.354 1.545-1.875 0-4.965-.921-6.99-2.109l-.9 5.555C5.175 22.99 8.385 24 11.714 24c2.641 0 4.843-.624 6.328-1.813 1.664-1.305 2.525-3.236 2.525-5.732 0-4.128-2.524-5.851-6.594-7.305h.003z\"/>";
let MARK_AIRTABLE: const u8[:] = "<path fill=\"currentColor\" d=\"M11.992 1.966c-.434 0-.87.086-1.28.257L1.779 5.917c-.503.208-.49.908.012 1.116l8.982 3.558a3.266 3.266 0 0 0 2.454 0l8.982-3.558c.503-.196.503-.908.012-1.116l-8.957-3.694a3.255 3.255 0 0 0-1.272-.257zM23.4 8.056a.589.589 0 0 0-.222.045l-10.012 3.877a.612.612 0 0 0-.38.564v8.896a.6.6 0 0 0 .821.552L23.62 18.1a.583.583 0 0 0 .38-.551V8.653a.6.6 0 0 0-.6-.596zM.676 8.095a.644.644 0 0 0-.48.19C.086 8.396 0 8.53 0 8.69v8.355c0 .442.515.737.908.54l6.27-3.006.307-.147 2.969-1.436c.466-.22.43-.908-.061-1.092L.883 8.138a.57.57 0 0 0-.207-.044z\"/>";
let MARK_NOTION: const u8[:] = "<path fill=\"currentColor\" d=\"M4.459 4.208c.746.606 1.026.56 2.428.466l13.215-.793c.28 0 .047-.28-.046-.326L17.86 1.968c-.42-.326-.981-.7-2.055-.607L3.01 2.295c-.466.046-.56.28-.374.466zm.793 3.08v13.904c0 .747.373 1.027 1.214.98l14.523-.84c.841-.046.935-.56.935-1.167V6.354c0-.606-.233-.933-.748-.887l-15.177.887c-.56.047-.747.327-.747.933zm14.337.745c.093.42 0 .84-.42.888l-.7.14v10.264c-.608.327-1.168.514-1.635.514-.748 0-.935-.234-1.495-.933l-4.577-7.186v6.952L12.21 19s0 .84-1.168.84l-3.222.186c-.093-.186 0-.653.327-.746l.84-.233V9.854L7.822 9.76c-.094-.42.14-1.026.793-1.073l3.456-.233 4.764 7.279v-6.44l-1.215-.139c-.093-.514.28-.887.747-.933zM1.936 1.035l13.31-.98c1.634-.14 2.055-.047 3.082.7l4.249 2.986c.7.513.934.653.934 1.213v16.378c0 1.026-.373 1.634-1.68 1.726l-15.458.934c-.98.047-1.448-.093-1.962-.747l-3.129-4.06c-.56-.747-.793-1.306-.793-1.96V2.667c0-.839.374-1.54 1.447-1.632z\"/>";
let MARK_LINEAR: const u8[:] = "<path fill=\"currentColor\" d=\"M2.886 4.18A11.982 11.982 0 0 1 11.99 0C18.624 0 24 5.376 24 12.009c0 3.64-1.62 6.903-4.18 9.105L2.887 4.18ZM1.817 5.626l16.556 16.556c-.524.33-1.075.62-1.65.866L.951 7.277c.247-.575.537-1.126.866-1.65ZM.322 9.163l14.515 14.515c-.71.172-1.443.282-2.195.322L0 11.358a12 12 0 0 1 .322-2.195Zm-.17 4.862 9.823 9.824a12.02 12.02 0 0 1-9.824-9.824Z\"/>";
let MARK_FIGMA: const u8[:] = "<path fill=\"currentColor\" d=\"M15.852 8.981h-4.588V0h4.588c2.476 0 4.49 2.014 4.49 4.49s-2.014 4.491-4.49 4.491zM12.735 7.51h3.117c1.665 0 3.019-1.355 3.019-3.019s-1.355-3.019-3.019-3.019h-3.117V7.51zm0 1.471H8.148c-2.476 0-4.49-2.014-4.49-4.49S5.672 0 8.148 0h4.588v8.981zm-4.587-7.51c-1.665 0-3.019 1.355-3.019 3.019s1.354 3.02 3.019 3.02h3.117V1.471H8.148zm4.587 15.019H8.148c-2.476 0-4.49-2.014-4.49-4.49s2.014-4.49 4.49-4.49h4.588v8.98zM8.148 8.981c-1.665 0-3.019 1.355-3.019 3.019s1.355 3.019 3.019 3.019h3.117V8.981H8.148zM8.172 24c-2.489 0-4.515-2.014-4.515-4.49s2.014-4.49 4.49-4.49h4.588v4.441c0 2.503-2.047 4.539-4.563 4.539zm-.024-7.51a3.023 3.023 0 0 0-3.019 3.019c0 1.665 1.365 3.019 3.044 3.019 1.705 0 3.093-1.376 3.093-3.068v-2.97H8.148zm7.704 0h-.098c-2.476 0-4.49-2.014-4.49-4.49s2.014-4.49 4.49-4.49h.098c2.476 0 4.49 2.014 4.49 4.49s-2.014 4.49-4.49 4.49zm-.097-7.509c-1.665 0-3.019 1.355-3.019 3.019s1.355 3.019 3.019 3.019h.098c1.665 0 3.019-1.355 3.019-3.019s-1.355-3.019-3.019-3.019h-.098z\"/>";
let MARK_SHOPIFY: const u8[:] = "<path fill=\"currentColor\" d=\"M15.337 23.979l7.216-1.561s-2.604-17.613-2.625-17.73c-.018-.116-.114-.192-.211-.192s-1.929-.136-1.929-.136-1.275-1.274-1.439-1.411c-.045-.037-.075-.057-.121-.074l-.914 21.104h.023zM11.71 11.305s-.81-.424-1.774-.424c-1.447 0-1.504.906-1.504 1.141 0 1.232 3.24 1.715 3.24 4.629 0 2.295-1.44 3.76-3.406 3.76-2.354 0-3.54-1.465-3.54-1.465l.646-2.086s1.245 1.066 2.28 1.066c.675 0 .975-.545.975-.932 0-1.619-2.654-1.694-2.654-4.359-.034-2.237 1.571-4.416 4.827-4.416 1.257 0 1.875.361 1.875.361l-.945 2.715-.02.01zM11.17.83c.136 0 .271.038.405.135-.984.465-2.064 1.639-2.508 3.992-.656.213-1.293.405-1.889.578C7.697 3.75 8.951.84 11.17.84V.83zm1.235 2.949v.135c-.754.232-1.583.484-2.394.736.466-1.777 1.333-2.645 2.085-2.971.193.501.309 1.176.309 2.1zm.539-2.234c.694.074 1.141.867 1.429 1.755-.349.114-.735.231-1.158.366v-.252c0-.752-.096-1.371-.271-1.871v.002zm2.992 1.289c-.02 0-.06.021-.078.021s-.289.075-.714.21c-.423-1.233-1.176-2.37-2.508-2.37h-.115C12.135.209 11.669 0 11.265 0 8.159 0 6.675 3.877 6.21 5.846c-1.194.365-2.063.636-2.16.674-.675.213-.694.232-.772.87-.075.462-1.83 14.063-1.83 14.063L15.009 24l.927-21.166z\"/>";
let MARK_VERCEL: const u8[:] = "<path fill=\"currentColor\" d=\"m12 1.608 12 20.784H0Z\"/>";
let MARK_CLICKUP: const u8[:] = "<path fill=\"currentColor\" d=\"M2 18.439l3.69-2.828c1.961 2.56 4.044 3.739 6.363 3.739 2.307 0 4.33-1.166 6.203-3.704L22 18.405C19.298 22.065 15.941 24 12.053 24 8.178 24 4.788 22.078 2 18.439zM12.04 6.15l-6.568 5.66-3.036-3.52L12.055 0l9.543 8.296-3.05 3.509z\"/>";
let MARK_WEBFLOW: const u8[:] = "<path fill=\"currentColor\" d=\"m24 4.515-7.658 14.97H9.149l3.205-6.204h-.144C9.566 16.713 5.621 18.973 0 19.485v-6.118s3.596-.213 5.71-2.435H0V4.515h6.417v5.278l.144-.001 2.622-5.277h4.854v5.244h.144l2.72-5.244H24Z\"/>";

enum CrmView { Companies, Deals, Contacts, Renewals }
enum CrmDisplayMode { Table, Board }
enum CrmStage { New, Qualified, Proposal, Negotiation, Won, Lost }
enum TagTone { Blue, Violet, Pink, Red, Green, Amber, Gray }

struct CrmCompany {
    idx: i64,
    id: const u8[:],
    name: const u8[:],
    category: const u8[:],
    domain: const u8[:],
    owner: const u8[:],
    value: i64,
    stage: CrmStage,
    contact: const u8[:],
    contact_email: const u8[:],
    contact_role: const u8[:],
    last_contact: const u8[:],
    next_step: const u8[:],
    renewal_date: const u8[:],
    note_author: const u8[:],
    note_body: const u8[:],
    note_time: const u8[:],
}

struct State {
    id_str: const u8[:],
    active_view: CrmView = CrmView.Companies,
    display_mode: CrmDisplayMode = CrmDisplayMode.Table,
    stage_filter: i64 = -1, // -1=All, 0..5=CrmStage
    toolbar_open: bool = false,
    saved_view_idx: i64 = 0, // 0=Head of Sales, 1=Enterprise EMEA, 2=Founder-led, 3=Partner channel
    saved_view_menu_open: bool = false,
    all_views_menu_open: bool = false,
    starred: bool = false,
    selected_mask: i64 = 0, // 10 rows
    deleted_mask: i64 = 0,
    // 10 rows x 3 bits packed in stage_packed (30 bits)
    stages_packed: i64 = 0,
    inspector_idx: i64 = -1, // -1=closed, 0..9
    picker_row: i64 = -1,    // -1=none, 0..9 inline stage picker
    search_buf: u8[..256] = [],
    note_buf: u8[..256] = [],
    logged_note: u8[..256] = [],
    logged_note_row: i64 = -1,
    active_nav: i64 = 1,
    sidebar_open: bool = true,
}

fn default_stages_packed() -> i64 {
    // 0:Notion=Negotiation(3), 1:Linear=Proposal(2), 2:Figma=Won(4), 3:Stripe=Qualified(1),
    // 4:Shopify=New(0), 5:Vercel=Proposal(2), 6:Airtable=Qualified(1), 7:HubSpot=New(0),
    // 8:ClickUp=Lost(5), 9:Webflow=Negotiation(3)
    (3 << 0) | (2 << 3) | (4 << 6) | (1 << 9) | (0 << 12) | (2 << 15) | (1 << 18) | (0 << 21) | (5 << 24) | (3 << 27)
}

fn new(id: const u8[:] = "crm") -> State {
    State {
        id_str: id,
        stages_packed: default_stages_packed(),
        ..
    }
}

fn stage_from_i64(v: i64) -> CrmStage {
    if v == 1 { CrmStage.Qualified }
    else if v == 2 { CrmStage.Proposal }
    else if v == 3 { CrmStage.Negotiation }
    else if v == 4 { CrmStage.Won }
    else if v == 5 { CrmStage.Lost }
    else { CrmStage.New }
}

fn stage_to_i64(s: CrmStage) -> i64 {
    match s { New => 0, Qualified => 1, Proposal => 2, Negotiation => 3, Won => 4, Lost => 5 }
}

fn get_row_stage(packed: i64, idx: i64) -> CrmStage {
    stage_from_i64((packed >> (idx * 3)) & 7)
}

fn set_row_stage(packed: i64, idx: i64, s: CrmStage) -> i64 {
    let sh = idx * 3;
    (packed & ~(7 << sh)) | ((stage_to_i64(s) & 7) << sh)
}

fn view_from_i64(v: i64) -> CrmView {
    if v == 1 { CrmView.Deals }
    else if v == 2 { CrmView.Contacts }
    else if v == 3 { CrmView.Renewals }
    else { CrmView.Companies }
}

fn view_to_i64(v: CrmView) -> i64 {
    match v { Companies => 0, Deals => 1, Contacts => 2, Renewals => 3 }
}

fn view_label(ui: const kui_ui::Ui&, v: CrmView) -> const u8[:] {
    match v {
        Companies => kui::tr(ui, "Company CRM", "客户台账"),
        Deals => kui::tr(ui, "Deals", "商机"),
        Contacts => kui::tr(ui, "Contacts", "联系人"),
        Renewals => kui::tr(ui, "Renewals", "续约"),
    }
}

fn stage_label(ui: const kui_ui::Ui&, s: CrmStage) -> const u8[:] {
    match s {
        New => kui::tr(ui, "New", "新建"),
        Qualified => kui::tr(ui, "Qualified", "已验证"),
        Proposal => kui::tr(ui, "Proposal", "方案报价"),
        Negotiation => kui::tr(ui, "Negotiation", "商务谈判"),
        Won => kui::tr(ui, "Won", "已赢单"),
        Lost => kui::tr(ui, "Lost", "已输单"),
    }
}

fn stage_prob(s: CrmStage) -> i64 {
    match s { New => 15, Qualified => 35, Proposal => 60, Negotiation => 80, Won => 100, Lost => 0 }
}

fn stage_tone(s: CrmStage) -> TagTone {
    match s {
        New => TagTone.Gray,
        Qualified => TagTone.Blue,
        Proposal => TagTone.Violet,
        Negotiation => TagTone.Amber,
        Won => TagTone.Green,
        Lost => TagTone.Red,
    }
}

fn category_tone(idx: i64) -> TagTone {
    if idx == 1 || idx == 7 || idx == 8 { TagTone.Blue }      // Planning / CRM
    else if idx == 3 { TagTone.Violet }                        // Payments
    else if idx == 2 || idx == 9 { TagTone.Pink }              // Design
    else if idx == 4 { TagTone.Amber }                         // E-commerce
    else { TagTone.Gray }
}

fn saved_view_name(idx: i64) -> const u8[:] {
    if idx == 1 { "Enterprise EMEA" }
    else if idx == 2 { "Founder-led" }
    else if idx == 3 { "Partner channel" }
    else { "Head of Sales" }
}

fn company_at(idx: i64, stages_packed: i64) -> CrmCompany {
    let st = get_row_stage(stages_packed, idx);
    if idx == 0 {
        CrmCompany { idx: 0, id: "notion", name: "Notion", category: "Productivity", domain: "notion.so", owner: "Mara Klein", value: 48000, stage: st, contact: "Elena Rostova", contact_email: "elena@notion.so", contact_role: "VP Operations", last_contact: "Today", next_step: "Redline MSA clause 4", renewal_date: "Oct 14", note_author: "Mara Klein", note_body: "Legal reviewed redlines on SSO + audit log addendum; final sign-off Friday.", note_time: "Today · 10:15" }
    } else if idx == 1 {
        CrmCompany { idx: 1, id: "linear", name: "Linear", category: "Planning", domain: "linear.app", owner: "Jonas Weber", value: 12500, stage: st, contact: "Lukas Lindqvist", contact_email: "lukas@linear.app", contact_role: "Head of Engineering", last_contact: "Yesterday", next_step: "Demo triage sync", renewal_date: "Nov 02", note_author: "Jonas Weber", note_body: "Shared enterprise pricing deck with Linear buying group.", note_time: "2d ago" }
    } else if idx == 2 {
        CrmCompany { idx: 2, id: "figma", name: "Figma", category: "Design", domain: "figma.com", owner: "Mara Klein", value: 86000, stage: st, contact: "Clara Chen", contact_email: "clara@figma.com", contact_role: "Design Systems Lead", last_contact: "Mar 6", next_step: "Kickoff workshop", renewal_date: "Mar 06", note_author: "Mara Klein", note_body: "Confirmed 320 seats for workspace rollout across design systems and ops.", note_time: "3d ago" }
    } else if idx == 3 {
        CrmCompany { idx: 3, id: "stripe", name: "Stripe", category: "Payments", domain: "stripe.com", owner: "Lea Braun", value: 124000, stage: st, contact: "David Park", contact_email: "david@stripe.com", contact_role: "Enterprise Partnerships", last_contact: "Mar 5", next_step: "Security questionnaire", renewal_date: "Dec 01", note_author: "Lea Braun", note_body: "Security architecture review scheduled with enterprise infosec team.", note_time: "4d ago" }
    } else if idx == 4 {
        CrmCompany { idx: 4, id: "shopify", name: "Shopify", category: "E-commerce", domain: "shopify.com", owner: "Jonas Weber", value: 9800, stage: st, contact: "Hannah Moreau", contact_email: "hannah@shopify.com", contact_role: "Merchant Platform", last_contact: "Mar 4", next_step: "Discovery call", renewal_date: "Jan 18", note_author: "Jonas Weber", note_body: "Inbound interest from Merchant Platform tooling squad.", note_time: "5d ago" }
    } else if idx == 5 {
        CrmCompany { idx: 5, id: "vercel", name: "Vercel", category: "Developer Tools", domain: "vercel.com", owner: "Lea Braun", value: 62000, stage: st, contact: "Mateo Silva", contact_email: "mateo@vercel.com", contact_role: "VP Infrastructure", last_contact: "Mar 3", next_step: "Volume tier review", renewal_date: "Sep 28", note_author: "Lea Braun", note_body: "Reviewing annual seat commitment and enterprise SLA terms.", note_time: "6d ago" }
    } else if idx == 6 {
        CrmCompany { idx: 6, id: "airtable", name: "Airtable", category: "Productivity", domain: "airtable.com", owner: "Mara Klein", value: 37500, stage: st, contact: "Rachel Kim", contact_email: "rachel@airtable.com", contact_role: "Product Ops", last_contact: "Mar 1", next_step: "Stakeholder demo", renewal_date: "Nov 19", note_author: "Mara Klein", note_body: "Product Ops team evaluating workflow sync connectors.", note_time: "1w ago" }
    } else if idx == 7 {
        CrmCompany { idx: 7, id: "hubspot", name: "HubSpot", category: "CRM", domain: "hubspot.com", owner: "Tom Fischer", value: 21000, stage: st, contact: "Owen Gallagher", contact_email: "owen@hubspot.com", contact_role: "RevOps Director", last_contact: "Feb 27", next_step: "Intro sequence", renewal_date: "Feb 10", note_author: "Tom Fischer", note_body: "Sent RevOps benchmark deck and sandbox workspace invite.", note_time: "1w ago" }
    } else if idx == 8 {
        CrmCompany { idx: 8, id: "clickup", name: "ClickUp", category: "Planning", domain: "clickup.com", owner: "Tom Fischer", value: 6400, stage: st, contact: "Sofia Patel", contact_email: "sofia@clickup.com", contact_role: "Workspace Admin", last_contact: "Feb 25", next_step: "Revisit Q4", renewal_date: "Aug 30", note_author: "Tom Fischer", note_body: "Paused until Q4 budget cycle; requested follow-up after roadmap launch.", note_time: "2w ago" }
    } else {
        CrmCompany { idx: 9, id: "webflow", name: "Webflow", category: "Design", domain: "webflow.com", owner: "Lea Braun", value: 18900, stage: st, contact: "Noah Bennett", contact_email: "noah@webflow.com", contact_role: "Brand Studio Lead", last_contact: "Feb 24", next_step: "Procurement approval", renewal_date: "Oct 29", note_author: "Lea Braun", note_body: "Procurement approved MSA; awaiting final PO issuance.", note_time: "2w ago" }
    }
}

fn fmt_thousands(n: i64) -> u8[>..] {
    if n < 1000 { return str(n); }
    let hi = n / 1000;
    let lo = n % 1000;
    if lo < 10 { return str(hi, ",00", lo); }
    if lo < 100 { return str(hi, ",0", lo); }
    str(hi, ",", lo)
}

fn render_dtc_tag(ui: kui_ui::Ui&, label: const u8[:], tone: TagTone, p: kui::ProPalette) -> kui_ui::El {
    let bg = match tone {
        Blue => if p.dark { kgpui::hsla(218.0 / 360.0, 1.0, 0.65, 0.16) } else { kgpui::hsla(215.0 / 360.0, 1.0, 0.44, 0.08) },
        Violet => if p.dark { kui_ui::rgb(0xb98af0).opacity(0.18) } else { kui_ui::rgb(0xa651f0).opacity(0.09) },
        Pink => if p.dark { kui_ui::rgb(0xf06db5).opacity(0.16) } else { kui_ui::rgb(0xee3e9e).opacity(0.08) },
        Red => if p.dark { kui_ui::rgb(0xff6b5f).opacity(0.16) } else { kui_ui::rgb(0xf04438).opacity(0.09) },
        Green => if p.dark { kui_ui::rgb(0x7dcf9f).opacity(0.15) } else { kui_ui::rgb(0x5fc88a).opacity(0.12) },
        Amber => if p.dark { kui_ui::rgb(0xe6c24d).opacity(0.15) } else { kui_ui::rgb(0xe8b000).opacity(0.12) },
        Gray => if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.05) },
    };
    let fg = match tone {
        Blue => if p.dark { kui_ui::rgb(0x8bcbfe) } else { kui_ui::rgb(0x0190fe) },
        Violet => if p.dark { kui_ui::rgb(0xb98af0) } else { kui_ui::rgb(0x8a35d6) },
        Pink => if p.dark { kui_ui::rgb(0xf06db5) } else { kui_ui::rgb(0xc21f78) },
        Red => if p.dark { kui_ui::rgb(0xff8a7a) } else { kui_ui::rgb(0xd92d20) },
        Green => if p.dark { kui_ui::rgb(0x7dcf9f) } else { kui_ui::rgb(0x1e8a4f) },
        Amber => if p.dark { kui_ui::rgb(0xe6c24d) } else { kui_ui::rgb(0x8f6c00) },
        Gray => p.text,
    };
    kui_ui::div(ui)
        .h(20.0)
        .px_pad(6.0)
        .rounded(5.0)
        .bg(bg)
        .flex_none()
        .flex_row()
        .items_center()
        .child(kui_ui::text_el(ui, label).text_size(11.5).font_medium().text_color(fg).whitespace_nowrap())
}

fn render_company_logo(ui: kui_ui::Ui&, idx: i64, side: f32, p: kui::ProPalette) -> kui_ui::El {
    let gs = max(10.0, side * 0.65);
    let mono = if p.dark { p.ink } else { kui_ui::rgb(0x171717) };
    let mark = if idx == 0 { kui::pro_svg(ui, MARK_NOTION, gs, 24.0, mono) }
        else if idx == 1 { kui::pro_svg(ui, MARK_LINEAR, gs, 24.0, kui_ui::rgb(0x5e6ad2)) }
        else if idx == 2 { kui::pro_svg(ui, MARK_FIGMA, gs, 24.0, kui_ui::rgb(0xf24e1e)) }
        else if idx == 3 { kui::pro_svg(ui, MARK_STRIPE, gs, 24.0, kui_ui::rgb(0x635bff)) }
        else if idx == 4 { kui::pro_svg(ui, MARK_SHOPIFY, gs, 24.0, kui_ui::rgb(0x5fc88a)) }
        else if idx == 5 { kui::pro_svg(ui, MARK_VERCEL, gs, 24.0, mono) }
        else if idx == 6 { kui::pro_svg(ui, MARK_AIRTABLE, gs, 24.0, kui_ui::rgb(0x18bfff)) }
        else if idx == 7 { kui::pro_svg(ui, MARK_HUBSPOT, gs, 24.0, kui_ui::rgb(0xff7a59)) }
        else if idx == 8 { kui::pro_svg(ui, MARK_CLICKUP, gs, 24.0, kui_ui::rgb(0xa651f0)) }
        else { kui::pro_svg(ui, MARK_WEBFLOW, gs, 24.0, kui_ui::rgb(0x0190fe)) };
    kui_ui::div(ui)
        .size(side)
        .flex_none()
        .rounded(4.5)
        .bg(p.logo_tile)
        .border_1()
        .border_color(if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) })
        .flex_row()
        .items_center()
        .justify_center()
        .child(mark)
}

fn render_tab_badge(ui: kui_ui::Ui&, v: CrmView, p: kui::ProPalette) -> kui_ui::El {
    let bg = match v {
        Companies => kui_ui::rgb(0xff7a59),
        Deals => kui_ui::rgb(0x635bff),
        Contacts => kui_ui::rgb(0x18bfff),
        Renewals => kui_ui::rgb(0x171717),
    };
    let mark = match v {
        Companies => MARK_HUBSPOT,
        Deals => MARK_STRIPE,
        Contacts => MARK_AIRTABLE,
        Renewals => MARK_NOTION,
    };
    var tile = kui_ui::div(ui)
        .size(18.0)
        .flex_none()
        .rounded(5.0)
        .bg(bg)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_svg(ui, mark, 11.0, 24.0, kui_ui::rgb(0xffffff)));
    if v == CrmView.Renewals && p.dark { tile = tile.border_1().border_color(p.line_strong); }
    tile
}

fn render_text_box(ui: kui_ui::Ui&, eid: u64, buf: u8[..256]&, placeholder: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    var ed = kui::Editor { id: eid, mode: kui::InputMode.Single, placeholder: placeholder, value: buf, cursor: buf.len, .. };
    let _ = ed.handle_input(ui);
    buf = ed.value;
    let empty = buf.len == 0;
    let shown: const u8[:] = if empty { placeholder } else { buf };
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.TextInput)
        .aria_label(placeholder)
        .tab_index(0)
        .flex_1()
        .min_w(0.0)
        .h_full()
        .flex_row()
        .items_center()
        .cursor_text()
        .overflow_hidden()
        .child(kui_ui::text_el(ui, shown).text_size(12.0).text_color(if empty { p.faint } else { p.ink }).whitespace_nowrap().truncate())
}

fn crm_nav_items(ui: const kui_ui::Ui&) -> kui::ShellNavItem[8] {
    [
        kui::ShellNavItem { id: "home", label: kui::tr(ui, "Home", "首页"), icon: kui::ProIcon.Home, badge: "" },
        kui::ShellNavItem { id: "companies", label: kui::tr(ui, "Companies", "公司客户"), icon: kui::ProIcon.Building, badge: "284" },
        kui::ShellNavItem { id: "contacts", label: kui::tr(ui, "Contacts", "联系人"), icon: kui::ProIcon.Users, badge: "" },
        kui::ShellNavItem { id: "deals", label: kui::tr(ui, "Deals", "商机"), icon: kui::ProIcon.Coins, badge: "" },
        kui::ShellNavItem { id: "reports", label: kui::tr(ui, "Reports", "报表"), icon: kui::ProIcon.UsageChart, badge: "" },
        kui::ShellNavItem { id: "new-business", label: kui::tr(ui, "New business", "新业务"), icon: kui::ProIcon.Globe, badge: "" },
        kui::ShellNavItem { id: "renewals", label: kui::tr(ui, "Renewals", "续约"), icon: kui::ProIcon.Refresh, badge: "" },
        kui::ShellNavItem { id: "partnerships", label: kui::tr(ui, "Partnerships", "合作方"), icon: kui::ProIcon.Users, badge: "" },
    ]
}

fn matches_filters(c: CrmCompany, stage_filter: i64, query: const u8[:]) -> bool {
    if stage_filter >= 0 && stage_to_i64(c.stage) != stage_filter { return false; }
    if query.len == 0 { return true; }
    kui::contains_ci(c.name, query)
        || kui::contains_ci(c.category, query)
        || kui::contains_ci(c.domain, query)
        || kui::contains_ci(c.owner, query)
        || kui::contains_ci(c.contact, query)
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let root_id = kui_ui::eid_hash(st.id_str);
    let compact = ui.viewport_w < 860.0;
    let underline_c = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.22) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.16) };
    let sel_tint = if p.dark { kgpui::hsla(218.0 / 360.0, 1.0, 0.65, 0.14) } else { kgpui::hsla(215.0 / 360.0, 1.0, 0.44, 0.05) };

    // ── Top breadcrumb bar ───────────────────────────────────────────────────────
    let sv_eid = kui_ui::eid_child(root_id, "saved-view-btn");
    if ui.was_clicked(sv_eid) {
        st.saved_view_menu_open = !st.saved_view_menu_open;
        st.all_views_menu_open = false;
    }
    let star_eid = kui_ui::eid_child(root_id, "fav-star");
    if ui.was_clicked(star_eid) { st.starred = !st.starred; }

    let top_bar = kui_ui::div(ui)
        .h(44.0)
        .px_pad(16.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Folder, 14.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Sales", "商务")).text_size(13.0).text_color(p.muted).whitespace_nowrap())
                .child(kui_ui::text_el(ui, "/").text_size(13.0).text_color(p.faint))
                .child(
                    kui_ui::div(ui)
                        .id_u64(sv_eid)
                        .role(kgpui::Role.Button)
                        .tab_index(0)
                        .h(26.0)
                        .px_pad(6.0)
                        .rounded(7.0)
                        .hover_bg(p.hover)
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .cursor_pointer()
                        .child(kui_ui::text_el(ui, saved_view_name(st.saved_view_idx)).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 13.0, p.muted)),
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(star_eid)
                        .role(kgpui::Role.Button)
                        .tab_index(0)
                        .size(26.0)
                        .rounded(7.0)
                        .hover_bg(p.hover)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(if st.starred {
                            kui::pro_svg(ui, ICON_STAR_FILLED, 14.0, 24.0, p.amber)
                        } else {
                            kui::pro_icon(ui, kui::ProIcon.Star, 14.0, p.muted)
                        }),
                ),
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(kui::pro_badge(ui, kui::tr(ui, "Live", "实时"), kui::ProTone.Neutral, true)),
        );

    // ── Open views tab bar ───────────────────────────────────────────────────────
    let all_v_eid = kui_ui::eid_child(root_id, "all-views-btn");
    if ui.was_clicked(all_v_eid) {
        st.all_views_menu_open = !st.all_views_menu_open;
        st.saved_view_menu_open = false;
    }
    let tb_tog_eid = kui_ui::eid_child(root_id, "new-view-btn");
    if ui.was_clicked(tb_tog_eid) {
        st.toolbar_open = !st.toolbar_open;
    }

    var tabs_row = kui_ui::div(ui)
        .px_pad(14.0)
        .pb(10.0)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(4.0)
        .overflow_x_scroll()
        .child(
            kui_ui::div(ui)
                .id_u64(tb_tog_eid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .size(28.0)
                .flex_none()
                .rounded(8.0)
                .bg(if st.toolbar_open { p.chip } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui::pro_svg(ui, ICON_NEW_VIEW, 15.0, 24.0, p.muted)),
        )
        .child(
            kui_ui::div(ui)
                .id_u64(all_v_eid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .size(28.0)
                .flex_none()
                .rounded(8.0)
                .bg(if st.all_views_menu_open { p.chip } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui::pro_svg(ui, ICON_ALL_VIEWS, 15.0, 24.0, p.muted)),
        )
        .child(kui_ui::div(ui).w(1.0).h(18.0).ml(4.0).mr(4.0).flex_none().bg(p.line));

    for vi in 0..4 {
        let v = view_from_i64(vi);
        let t_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "tab"), vi);
        if ui.was_clicked(t_eid) {
            st.active_view = v;
            st.picker_row = -1;
        }
        let sel = st.active_view == v;
        tabs_row = tabs_row.child(
            kui_ui::div(ui)
                .id_u64(t_eid)
                .role(kgpui::Role.Tab)
                .tab_index(0)
                .h(30.0)
                .pl(9.0)
                .pr(11.0)
                .flex_none()
                .rounded(8.0)
                .bg(if sel { p.chip } else { kgpui::transparent_black() })
                .hover_bg(if sel { p.chip } else { p.hover })
                .flex_row()
                .items_center()
                .gap(7.0)
                .cursor_pointer()
                .child(render_tab_badge(ui, v, p))
                .child(kui_ui::text_el(ui, view_label(ui, v)).text_size(12.5).text_color(if sel { p.ink } else { p.muted }).whitespace_nowrap()),
        );
    }

    // ── Compute live pipeline metrics ────────────────────────────────────────────
    var total_pipeline: i64 = 0;
    var weighted_forecast: i64 = 0;
    var closed_won: i64 = 0;
    var active_cnt: i64 = 0;
    var alive_cnt: i64 = 0;
    for ri in 0..10 {
        if ((st.deleted_mask >> ri) & 1) == 0 {
            alive_cnt += 1;
            let c = company_at(ri, st.stages_packed);
            total_pipeline += c.value;
            weighted_forecast += (c.value * stage_prob(c.stage)) / 100;
            if c.stage == CrmStage.Won { closed_won += c.value; }
            if c.stage != CrmStage.Won && c.stage != CrmStage.Lost { active_cnt += 1; }
        }
    }

    // ── KPI + Stage Filters + Search + Table/Board switch ────────────────────────
    let show_toolbar = st.active_view == CrmView.Deals || st.toolbar_open || st.display_mode == CrmDisplayMode.Board || st.stage_filter >= 0;
    var toolbar_wrap = kui_ui::div(ui).flex_none().flex_col();

    if st.active_view == CrmView.Deals {
        let kpi_row = kui_ui::div(ui)
            .px_pad(12.0)
            .pb(10.0)
            .flex_row()
            .flex_wrap()
            .gap(8.0)
            .child(
                kui_ui::div(ui).flex_1().min_w(130.0).p(10.0).rounded(10.0).bg(p.card).border_1().border_color(p.line).flex_col().gap(4.0)
                    .child(kui_ui::div(ui).flex_row().items_center().justify_between().child(kui_ui::text_el(ui, kui::tr(ui, "Total pipeline", "总漏斗金额")).text_size(11.5).text_color(p.muted)).child(kui::pro_badge(ui, "Q1", kui::ProTone.Blue, false)))
                    .child(kui_ui::text_el(ui, str("$", fmt_thousands(total_pipeline))).text_size(15.5).font_semibold().text_color(p.strong)),
            )
            .child(
                kui_ui::div(ui).flex_1().min_w(130.0).p(10.0).rounded(10.0).bg(p.card).border_1().border_color(p.line).flex_col().gap(4.0)
                    .child(kui_ui::div(ui).flex_row().items_center().justify_between().child(kui_ui::text_el(ui, kui::tr(ui, "Weighted forecast", "加权预测")).text_size(11.5).text_color(p.muted)).child(kui::pro_badge(ui, "Prob.", kui::ProTone.Purple, false)))
                    .child(kui_ui::text_el(ui, str("$", fmt_thousands(weighted_forecast))).text_size(15.5).font_semibold().text_color(p.strong)),
            )
            .child(
                kui_ui::div(ui).flex_1().min_w(130.0).p(10.0).rounded(10.0).bg(p.card).border_1().border_color(p.line).flex_col().gap(4.0)
                    .child(kui_ui::div(ui).flex_row().items_center().justify_between().child(kui_ui::text_el(ui, kui::tr(ui, "Closed won", "已赢单")).text_size(11.5).text_color(p.muted)).child(kui::pro_badge(ui, "+14%", kui::ProTone.Green, false)))
                    .child(kui_ui::text_el(ui, str("$", fmt_thousands(closed_won))).text_size(15.5).font_semibold().text_color(p.strong)),
            )
            .child(
                kui_ui::div(ui).flex_1().min_w(130.0).p(10.0).rounded(10.0).bg(p.card).border_1().border_color(p.line).flex_col().gap(4.0)
                    .child(kui_ui::div(ui).flex_row().items_center().justify_between().child(kui_ui::text_el(ui, kui::tr(ui, "Open deals", "活跃商机")).text_size(11.5).text_color(p.muted)).child(kui::pro_badge(ui, "Live", kui::ProTone.Neutral, false)))
                    .child(kui_ui::text_el(ui, str(active_cnt, " ", kui::tr(ui, "active", "进行中"))).text_size(15.5).font_semibold().text_color(p.strong)),
            );
        toolbar_wrap = toolbar_wrap.child(kpi_row);
    }

    if show_toolbar {
        var stage_pills = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(4.0);
        let all_f_eid = kui_ui::eid_child(root_id, "flt-all");
        if ui.was_clicked(all_f_eid) { st.stage_filter = -1; }
        let all_on = st.stage_filter < 0;
        stage_pills = stage_pills.child(
            kui_ui::div(ui)
                .id_u64(all_f_eid)
                .role(kgpui::Role.Tab)
                .tab_index(0)
                .h(25.0)
                .px_pad(8.0)
                .rounded(6.0)
                .bg(if all_on { p.select } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .border_1()
                .border_color(if all_on { p.line_strong } else { p.line })
                .flex_row()
                .items_center()
                .gap(5.0)
                .cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "All", "全部")).text_size(11.5).text_color(if all_on { p.ink } else { p.text }).whitespace_nowrap())
                .child(kui_ui::text_el(ui, str(alive_cnt)).text_size(10.5).text_color(p.faint)),
        );

        let f_order: i64[6] = [1, 2, 3, 4, 0, 5];
        for fi in 0..6 {
            let sid_i = f_order[fi];
            let s_val = stage_from_i64(sid_i);
            let f_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "flt-st"), fi);
            if ui.was_clicked(f_eid) { st.stage_filter = sid_i; }
            var cnt: i64 = 0;
            for ri in 0..10 {
                if ((st.deleted_mask >> ri) & 1) == 0 && stage_to_i64(get_row_stage(st.stages_packed, ri)) == sid_i {
                    cnt += 1;
                }
            }
            let on = st.stage_filter == sid_i;
            stage_pills = stage_pills.child(
                kui_ui::div(ui)
                    .id_u64(f_eid)
                    .role(kgpui::Role.Tab)
                    .tab_index(0)
                    .h(25.0)
                    .px_pad(8.0)
                    .rounded(6.0)
                    .bg(if on { p.select } else { kgpui::transparent_black() })
                    .hover_bg(p.hover)
                    .border_1()
                    .border_color(if on { p.line_strong } else { p.line })
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, stage_label(ui, s_val)).text_size(11.5).text_color(if on { p.ink } else { p.text }).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, str(cnt)).text_size(10.5).text_color(p.faint)),
            );
        }

        let search_in = render_text_box(ui, kui_ui::eid_child(root_id, "crm-search"), st.search_buf, kui::tr(ui, "Filter companies or owners…", "筛选客户或负责人…"));
        let search_box = kui_ui::div(ui)
            .h(27.0)
            .w(168.0)
            .px_pad(8.0)
            .rounded(7.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(kui::pro_icon(ui, kui::ProIcon.Search, 12.0, p.muted))
            .child(search_in);

        let mt_eid = kui_ui::eid_child(root_id, "mode-table");
        let mb_eid = kui_ui::eid_child(root_id, "mode-board");
        if ui.was_clicked(mt_eid) { st.display_mode = CrmDisplayMode.Table; }
        if ui.was_clicked(mb_eid) { st.display_mode = CrmDisplayMode.Board; }
        let is_tbl = st.display_mode == CrmDisplayMode.Table;

        let mode_switch = kui_ui::div(ui)
            .h(27.0)
            .p(2.0)
            .rounded(7.0)
            .bg(p.chip)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(2.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(mt_eid)
                    .role(kgpui::Role.Button)
                    .tab_index(0)
                    .size(23.0)
                    .rounded(5.0)
                    .bg(if is_tbl { p.card } else { kgpui::transparent_black() })
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.List, 13.0, if is_tbl { p.ink } else { p.muted })),
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(mb_eid)
                    .role(kgpui::Role.Button)
                    .tab_index(0)
                    .size(23.0)
                    .rounded(5.0)
                    .bg(if !is_tbl { p.card } else { kgpui::transparent_black() })
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Grid, 13.0, if !is_tbl { p.ink } else { p.muted })),
            );

        toolbar_wrap = toolbar_wrap.child(
            kui_ui::div(ui)
                .px_pad(12.0)
                .pb(10.0)
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(stage_pills)
                .child(kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0).child(search_box).child(mode_switch)),
        );
    }

    // ── Main content: Table OR Pipeline Board ────────────────────────────────────
    var main_card_body = kui_ui::div(ui).w_full();
    if st.display_mode == CrmDisplayMode.Board {
        var board = kui_ui::div(ui)
            .p(12.0)
            .min_w(720.0)
            .flex_row()
            .items_start()
            .gap(10.0);

        for si in 0..5 {
            let st_v = stage_from_i64(si);
            var col_sum: i64 = 0;
            var cards = kui_ui::div(ui).flex_col().gap(8.0);
            for ri in 0..10 {
                if ((st.deleted_mask >> ri) & 1) == 0 {
                    let c = company_at(ri, st.stages_packed);
                    if c.stage == st_v && matches_filters(c, st.stage_filter, st.search_buf) {
                        col_sum += c.value;
                        let card_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "bd-card"), ri);
                        if ui.was_clicked(card_eid) { st.inspector_idx = ri; }
                        let is_sel = st.inspector_idx == ri;
                        cards = cards.child(
                            kui_ui::div(ui)
                                .id_u64(card_eid)
                                .role(kgpui::Role.Button)
                                .tab_index(0)
                                .p(9.0)
                                .rounded(9.0)
                                .bg(p.panel)
                                .border_1()
                                .border_color(if is_sel { p.blue } else { p.line })
                                .hover_bg(p.hover)
                                .flex_col()
                                .gap(6.0)
                                .cursor_pointer()
                                .child(
                                    kui_ui::div(ui)
                                        .flex_row()
                                        .items_center()
                                        .gap(6.0)
                                        .child(render_company_logo(ui, ri, 18.0, p))
                                        .child(kui_ui::text_el(ui, c.name).flex_1().min_w(0.0).truncate().text_size(12.5).font_medium().text_color(p.ink))
                                        .child(kui_ui::text_el(ui, str("$", fmt_thousands(c.value))).flex_none().text_size(11.5).font_semibold().text_color(p.strong).whitespace_nowrap()),
                                )
                                .child(
                                    kui_ui::div(ui)
                                        .flex_row()
                                        .items_center()
                                        .justify_between()
                                        .gap(4.0)
                                        .child(render_dtc_tag(ui, c.category, category_tone(ri), p))
                                        .child(kui_ui::text_el(ui, str(stage_prob(c.stage), "%")).text_size(11.0).text_color(p.muted)),
                                )
                                .child(
                                    kui_ui::div(ui)
                                        .pt(4.0)
                                        .border_t_1()
                                        .border_color(p.line_soft)
                                        .flex_row()
                                        .items_center()
                                        .justify_between()
                                        .child(
                                            kui_ui::div(ui)
                                                .flex_row()
                                                .items_center()
                                                .gap(5.0)
                                                .child(kui::pro_person_avatar(ui, c.owner, 16.0))
                                                .child(kui_ui::text_el(ui, c.owner).text_size(11.0).text_color(p.text).truncate()),
                                        )
                                        .child(kui_ui::text_el(ui, c.last_contact).text_size(10.5).text_color(p.faint).whitespace_nowrap()),
                                ),
                        );
                    }
                }
            }

            board = board.child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w(136.0)
                    .p(8.0)
                    .rounded(10.0)
                    .bg(p.subtle)
                    .border_1()
                    .border_color(p.line)
                    .flex_col()
                    .gap(8.0)
                    .child(
                        kui_ui::div(ui)
                            .px_pad(2.0)
                            .flex_row()
                            .items_center()
                            .justify_between()
                            .child(render_dtc_tag(ui, stage_label(ui, st_v), stage_tone(st_v), p))
                            .child(kui_ui::text_el(ui, str("$", fmt_thousands(col_sum))).text_size(11.0).text_color(p.muted).whitespace_nowrap()),
                    )
                    .child(cards),
            );
        }
        main_card_body = main_card_body.child(board);
    } else {
        // Table mode
        let chk_all_eid = kui_ui::eid_child(root_id, "chk-all");
        let all_sel = st.selected_mask != 0 && (st.selected_mask == (~st.deleted_mask & 0x3FF));
        if ui.was_clicked(chk_all_eid) {
            st.selected_mask = if all_sel { 0 } else { ~st.deleted_mask & 0x3FF };
        }

        let is_contacts = st.active_view == CrmView.Contacts;
        let is_renewals = st.active_view == CrmView.Renewals;

        var thead = kui_ui::div(ui)
            .h(36.0)
            .w_full()
            .flex_none()
            .flex_row()
            .items_center()
            .child(
                kui_ui::div(ui)
                    .w(36.0)
                    .h_full()
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(
                        kui_ui::div(ui)
                            .id_u64(chk_all_eid)
                            .role(kgpui::Role.CheckBox)
                            .tab_index(0)
                            .size(14.0)
                            .rounded(4.0)
                            .bg(if all_sel { p.primary } else { p.card })
                            .border_1()
                            .border_color(if all_sel { p.primary } else { p.line_strong })
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .cursor_pointer()
                            .when(all_sel) { it.child(kui::pro_icon(ui, kui::ProIcon.Check, 10.0, p.on_primary)) },
                    ),
            );

        if is_contacts {
            thead = thead
                .child(kui_ui::div(ui).flex_1().min_w(120.0).px_pad(10.0).flex_row().items_center().gap(6.0).child(kui::pro_icon(ui, kui::ProIcon.User, 13.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Contact", "联系人")).text_size(12.0).font_medium().text_color(p.text)))
                .child(kui_ui::div(ui).w(110.0).flex_none().px_pad(8.0).flex_row().items_center().gap(6.0).child(kui::pro_svg(ui, ICON_COL_TEXT, 13.0, 24.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Company", "公司")).text_size(12.0).font_medium().text_color(p.text)))
                .child(kui_ui::div(ui).flex_1().min_w(130.0).px_pad(8.0).flex_row().items_center().gap(6.0).child(kui::pro_icon(ui, kui::ProIcon.Mail, 13.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Email", "邮箱")).text_size(12.0).font_medium().text_color(p.text)))
                .child(kui_ui::div(ui).w(120.0).flex_none().px_pad(8.0).flex_row().items_center().gap(6.0).child(kui::pro_svg(ui, ICON_COL_TAG, 13.0, 24.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Role", "职位")).text_size(12.0).font_medium().text_color(p.text)))
                .child(kui_ui::div(ui).w(96.0).flex_none().px_pad(8.0).flex_row().items_center().gap(6.0).child(kui::pro_icon(ui, kui::ProIcon.Users, 13.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Owner", "负责人")).text_size(12.0).font_medium().text_color(p.text)))
                .child(kui_ui::div(ui).w(102.0).flex_none().px_pad(6.0).flex_row().items_center().gap(5.0).child(kui::pro_icon(ui, kui::ProIcon.Calendar, 13.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Last contact", "最近联系")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap()));
        } else if is_renewals {
            thead = thead
                .child(kui_ui::div(ui).flex_1().min_w(120.0).px_pad(10.0).flex_row().items_center().gap(6.0).child(kui::pro_svg(ui, ICON_COL_TEXT, 13.0, 24.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Company", "公司")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap()))
                .child(kui_ui::div(ui).w(84.0).flex_none().px_pad(8.0).flex_row().items_center().gap(6.0).child(kui::pro_icon(ui, kui::ProIcon.Coins, 13.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "ARR", "年度合同额")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap()))
                .child(kui_ui::div(ui).w(106.0).flex_none().px_pad(6.0).flex_row().items_center().gap(5.0).child(kui::pro_icon(ui, kui::ProIcon.Calendar, 13.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Renewal date", "续约日期")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap()))
                .child(kui_ui::div(ui).w(104.0).flex_none().px_pad(8.0).flex_row().items_center().gap(6.0).child(kui::pro_svg(ui, ICON_COL_STAGE, 13.0, 24.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Stage", "阶段")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap()))
                .child(kui_ui::div(ui).w(108.0).flex_none().px_pad(8.0).flex_row().items_center().gap(6.0).child(kui::pro_icon(ui, kui::ProIcon.User, 13.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Owner", "负责人")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap()))
                .child(kui_ui::div(ui).flex_1().min_w(120.0).px_pad(8.0).flex_row().items_center().gap(6.0).child(kui::pro_icon(ui, kui::ProIcon.Activity, 13.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Next step", "下一步")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap()));
        } else {
            thead = thead
                .child(kui_ui::div(ui).flex_1().min_w(114.0).px_pad(10.0).flex_row().items_center().gap(6.0).child(kui::pro_svg(ui, ICON_COL_TEXT, 13.0, 24.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Company", "公司")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap()))
                .child(kui_ui::div(ui).w(108.0).flex_none().px_pad(8.0).flex_row().items_center().gap(6.0).child(kui::pro_svg(ui, ICON_COL_TAG, 13.0, 24.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Category", "行业分类")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap()))
                .child(kui_ui::div(ui).w(92.0).flex_none().px_pad(8.0).flex_row().items_center().gap(6.0).child(kui::pro_icon(ui, kui::ProIcon.Link, 13.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Domain", "域名")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap()))
                .child(kui_ui::div(ui).w(90.0).flex_none().px_pad(8.0).flex_row().items_center().gap(6.0).child(kui::pro_icon(ui, kui::ProIcon.User, 13.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Owner", "负责人")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap()))
                .child(kui_ui::div(ui).w(74.0).flex_none().px_pad(8.0).flex_row().items_center().gap(6.0).child(kui::pro_icon(ui, kui::ProIcon.Coins, 13.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Value", "金额")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap()))
                .child(kui_ui::div(ui).w(96.0).flex_none().px_pad(8.0).flex_row().items_center().gap(6.0).child(kui::pro_svg(ui, ICON_COL_STAGE, 13.0, 24.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Stage", "阶段")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap()))
                .child(kui_ui::div(ui).w(104.0).flex_none().px_pad(6.0).flex_row().items_center().gap(5.0).child(kui::pro_icon(ui, kui::ProIcon.Calendar, 13.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Last contact", "最近联系")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap()));
        }

        var tbl = kui_ui::div(ui).w_full().min_w(640.0).flex_col().child(thead);
        var vis_cnt: i64 = 0;

        for ri in 0..10 {
            let ri64 = ri;
            if ((st.deleted_mask >> ri64) & 1) == 0 {
                let c = company_at(ri64, st.stages_packed);
                if matches_filters(c, st.stage_filter, st.search_buf) {
                    vis_cnt += 1;
                    let chk_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "chk-row"), ri);
                    let insp_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "insp-row"), ri);
                    let st_pick_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "st-cell"), ri);

                    if ui.was_clicked(chk_eid) {
                        st.selected_mask = st.selected_mask ^ (1 << ri64);
                    }
                    if ui.was_clicked(insp_eid) {
                        st.inspector_idx = if st.inspector_idx == ri64 { -1 } else { ri64 };
                    }
                    if ui.was_clicked(st_pick_eid) {
                        st.picker_row = if st.picker_row == ri64 { -1 } else { ri64 };
                    }

                    let is_chk = ((st.selected_mask >> ri64) & 1) != 0;
                    let is_insp = st.inspector_idx == ri64;

                    var row = kui_ui::div(ui)
                        .h(40.0)
                        .w_full()
                        .flex_none()
                        .border_t_1()
                        .border_color(p.line)
                        .bg(if is_chk || is_insp { sel_tint } else { kgpui::transparent_black() })
                        .hover_bg(if is_chk || is_insp { sel_tint } else { p.hover })
                        .flex_row()
                        .items_center()
                        .child(
                            kui_ui::div(ui)
                                .w(36.0)
                                .h_full()
                                .flex_none()
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(
                                    kui_ui::div(ui)
                                        .id_u64(chk_eid)
                                        .role(kgpui::Role.CheckBox)
                                        .tab_index(0)
                                        .size(14.0)
                                        .rounded(4.0)
                                        .bg(if is_chk { p.primary } else { p.card })
                                        .border_1()
                                        .border_color(if is_chk { p.primary } else { p.line_strong })
                                        .flex_row()
                                        .items_center()
                                        .justify_center()
                                        .cursor_pointer()
                                        .when(is_chk) { it.child(kui::pro_icon(ui, kui::ProIcon.Check, 10.0, p.on_primary)) },
                                ),
                        );

                    if is_contacts {
                        row = row
                            .child(
                                kui_ui::div(ui).id_u64(insp_eid).flex_1().min_w(120.0).px_pad(10.0).h_full().flex_row().items_center().gap(7.0).cursor_pointer()
                                    .child(kui::pro_person_avatar(ui, c.contact, 18.0))
                                    .child(kui_ui::text_el(ui, c.contact).truncate().text_size(12.5).font_medium().text_color(p.ink)),
                            )
                            .child(kui_ui::div(ui).w(110.0).flex_none().px_pad(8.0).flex_row().items_center().gap(6.0).child(render_company_logo(ui, ri64, 16.0, p)).child(kui_ui::text_el(ui, c.name).truncate().text_size(12.5).text_color(p.ink)))
                            .child(kui_ui::div(ui).flex_1().min_w(130.0).px_pad(8.0).flex_row().items_center().child(kui_ui::div(ui).border_b_1().border_color(underline_c).child(kui_ui::text_el(ui, c.contact_email).truncate().text_size(12.0).text_color(p.text))))
                            .child(kui_ui::div(ui).w(120.0).flex_none().px_pad(8.0).child(kui_ui::text_el(ui, c.contact_role).truncate().text_size(12.0).text_color(p.text)))
                            .child(kui_ui::div(ui).w(96.0).flex_none().px_pad(8.0).child(kui_ui::text_el(ui, c.owner).truncate().text_size(12.0).text_color(p.text)))
                            .child(kui_ui::div(ui).w(102.0).flex_none().px_pad(6.0).child(kui_ui::text_el(ui, c.last_contact).truncate().text_size(12.0).text_color(p.text)));
                    } else if is_renewals {
                        row = row
                            .child(
                                kui_ui::div(ui).id_u64(insp_eid).flex_1().min_w(120.0).px_pad(10.0).h_full().flex_row().items_center().gap(7.0).cursor_pointer()
                                    .child(render_company_logo(ui, ri64, 16.0, p))
                                    .child(kui_ui::text_el(ui, c.name).truncate().text_size(12.5).font_medium().text_color(p.ink)),
                            )
                            .child(kui_ui::div(ui).w(84.0).flex_none().px_pad(8.0).child(kui_ui::text_el(ui, fmt_thousands(c.value)).text_size(12.5).text_color(p.text)))
                            .child(kui_ui::div(ui).w(106.0).flex_none().px_pad(6.0).child(kui_ui::text_el(ui, c.renewal_date).text_size(12.0).text_color(p.text)))
                            .child(kui_ui::div(ui).id_u64(st_pick_eid).w(104.0).flex_none().px_pad(8.0).h_full().flex_row().items_center().cursor_pointer().child(render_dtc_tag(ui, stage_label(ui, c.stage), stage_tone(c.stage), p)))
                            .child(kui_ui::div(ui).w(108.0).flex_none().px_pad(8.0).flex_row().items_center().gap(5.0).child(kui::pro_person_avatar(ui, c.owner, 16.0)).child(kui_ui::text_el(ui, c.owner).truncate().text_size(12.0).text_color(p.text)))
                            .child(kui_ui::div(ui).flex_1().min_w(120.0).px_pad(8.0).child(kui_ui::text_el(ui, c.next_step).truncate().text_size(12.0).text_color(p.text)));
                    } else {
                        row = row
                            .child(
                                kui_ui::div(ui).id_u64(insp_eid).flex_1().min_w(114.0).px_pad(10.0).h_full().flex_row().items_center().gap(7.0).cursor_pointer()
                                    .child(render_company_logo(ui, ri64, 16.0, p))
                                    .child(kui_ui::text_el(ui, c.name).flex_1().min_w(0.0).truncate().text_size(12.5).font_medium().text_color(p.ink))
                                    .child(kui::pro_icon(ui, kui::ProIcon.SidebarRight, 11.0, if is_insp { p.blue } else { p.faint })),
                            )
                            .child(kui_ui::div(ui).w(108.0).flex_none().px_pad(8.0).flex_row().items_center().child(render_dtc_tag(ui, c.category, category_tone(ri64), p)))
                            .child(kui_ui::div(ui).w(92.0).flex_none().px_pad(8.0).flex_row().items_center().child(kui_ui::div(ui).border_b_1().border_color(underline_c).child(kui_ui::text_el(ui, c.domain).truncate().text_size(12.0).text_color(p.text))))
                            .child(kui_ui::div(ui).w(90.0).flex_none().px_pad(8.0).child(kui_ui::text_el(ui, c.owner).truncate().text_size(12.0).text_color(p.text)))
                            .child(kui_ui::div(ui).w(74.0).flex_none().px_pad(8.0).child(kui_ui::text_el(ui, fmt_thousands(c.value)).text_size(12.5).text_color(p.text)))
                            .child(kui_ui::div(ui).id_u64(st_pick_eid).w(96.0).flex_none().px_pad(8.0).h_full().flex_row().items_center().cursor_pointer().child(render_dtc_tag(ui, stage_label(ui, c.stage), stage_tone(c.stage), p)))
                            .child(kui_ui::div(ui).w(104.0).flex_none().px_pad(6.0).child(kui_ui::text_el(ui, c.last_contact).truncate().text_size(12.0).text_color(p.text)));
                    }

                    tbl = tbl.child(row);

                    if st.picker_row == ri64 {
                        var pbar = kui_ui::div(ui)
                            .px_pad(44.0)
                            .py_pad(6.0)
                            .bg(p.subtle)
                            .border_t_1()
                            .border_color(p.line)
                            .flex_row()
                            .flex_wrap()
                            .items_center()
                            .gap(6.0);
                        for psi in 0..6 {
                            let pst = stage_from_i64(psi);
                            let peid = kui_ui::eid_index(kui_ui::eid_child(root_id, "pick-st"), psi);
                            if ui.was_clicked(peid) {
                                st.stages_packed = set_row_stage(st.stages_packed, ri64, pst);
                                st.picker_row = -1;
                            }
                            let cur = c.stage == pst;
                            var pbtn = kui_ui::div(ui)
                                .id_u64(peid)
                                .role(kgpui::Role.ListBoxOption)
                                .tab_index(0)
                                .h(26.0)
                                .px_pad(6.0)
                                .rounded(6.0)
                                .bg(if cur { p.select } else { kgpui::transparent_black() })
                                .hover_bg(p.hover)
                                .flex_row()
                                .items_center()
                                .gap(5.0)
                                .cursor_pointer()
                                .child(render_dtc_tag(ui, stage_label(ui, pst), stage_tone(pst), p));
                            if cur { pbtn = pbtn.child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.blue)); }
                            pbar = pbar.child(pbtn);
                        }
                        tbl = tbl.child(pbar);
                    }
                }
            }
        }

        if vis_cnt == 0 {
            let rst_btn, rst_hit = kui::pro_btn(ui, str(st.id_str, "-rst-flt"), kui::tr(ui, "Reset filters", "重置筛选"), kui::ProBtnStyle.Secondary, 28.0);
            if rst_hit {
                st.stage_filter = -1;
                st.search_buf = [];
                st.deleted_mask = 0;
            }
            tbl = tbl.child(
                kui_ui::div(ui)
                    .py_pad(36.0)
                    .border_t_1()
                    .border_color(p.line)
                    .flex_col()
                    .items_center()
                    .gap(10.0)
                    .child(kui::pro_empty_state(
                        ui,
                        kui::ProIcon.Filter,
                        kui::tr(ui, "No matching records", "没有匹配的客户记录"),
                        kui::tr(ui, "Try clearing your stage filter or search query.", "请尝试清除阶段筛选或搜索关键词。"),
                    ))
                    .child(rst_btn),
            );
        }

        // Footer bar (selection bulk bar or hint)
        var sel_cnt: i64 = 0;
        var sel_sum: i64 = 0;
        for ri in 0..10 {
            let ri64 = ri;
            if ((st.deleted_mask >> ri64) & 1) == 0 && ((st.selected_mask >> ri64) & 1) != 0 {
                sel_cnt += 1;
                sel_sum += company_at(ri64, st.stages_packed).value;
            }
        }

        var foot_left = kui_ui::div(ui).flex_row().items_center().gap(6.0);
        if sel_cnt > 0 {
            let cl_btn, cl_hit = kui::pro_btn(ui, str(st.id_str, "-bulk-cl"), kui::tr(ui, "Clear", "取消选择"), kui::ProBtnStyle.Ghost, 26.0);
            let dl_btn, dl_hit = kui::pro_btn_icon(ui, str(st.id_str, "-bulk-del"), kui::ProIcon.Trash, kui::tr(ui, "Delete", "删除"), kui::ProBtnStyle.Danger, 26.0);
            if cl_hit { st.selected_mask = 0; }
            if dl_hit {
                st.deleted_mask = st.deleted_mask | st.selected_mask;
                st.selected_mask = 0;
                st.inspector_idx = -1;
            }
            foot_left = foot_left
                .child(kui_ui::text_el(ui, str(sel_cnt, " ", kui::tr(ui, "selected", "项已选"))).text_size(12.5).font_medium().text_color(p.ink))
                .child(cl_btn)
                .child(dl_btn);
        } else {
            let restore_eid = kui_ui::eid_child(root_id, "restore-rows");
            if st.deleted_mask != 0 && ui.was_clicked(restore_eid) { st.deleted_mask = 0; }
            foot_left = foot_left.child(
                kui_ui::text_el(
                    ui,
                    str(vis_cnt, " ", kui::tr(ui, "records · click a company to inspect or stage to edit", "条记录 · 点击公司查看详情，点击阶段可切换")),
                )
                .text_size(12.0)
                .text_color(p.muted),
            );
            if st.deleted_mask != 0 {
                foot_left = foot_left.child(
                    kui_ui::div(ui).id_u64(restore_eid).px_pad(8.0).h(24.0).rounded(5.0).bg(p.chip).hover_bg(p.hover).flex_row().items_center().cursor_pointer()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Restore deleted", "恢复已删行")).text_size(11.5).text_color(p.ink)),
                );
            }
        }

        let foot_right: u8[>..] = if sel_cnt > 0 {
            str("$", fmt_thousands(sel_sum), " ", kui::tr(ui, "total", "合计"))
        } else {
            str("$", fmt_thousands(total_pipeline), " ", kui::tr(ui, "pipeline", "漏斗总额"))
        };

        tbl = tbl.child(
            kui_ui::div(ui)
                .min_h(42.0)
                .w_full()
                .px_pad(14.0)
                .py_pad(8.0)
                .border_t_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(12.0)
                .child(foot_left)
                .child(kui_ui::text_el(ui, foot_right).text_size(12.0).text_color(p.muted).whitespace_nowrap()),
        );
        main_card_body = main_card_body.child(tbl);
    }

    // ── Left workspace column ────────────────────────────────────────────────────
    var left_col = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .h_full()
        .pb(10.0)
        .flex_col()
        .child(top_bar)
        .child(tabs_row)
        .child(toolbar_wrap)
        .child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(root_id, "tbl-card"))
                .flex_1()
                .min_h(0.0)
                .ml(12.0)
                .mr(12.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .overflow_y_scroll()
                .overflow_x_scroll()
                .child(main_card_body),
        );

    // ── Main split: left table/board + optional right inspector panel ────────────
    var split = kui_ui::div(ui)
        .relative()
        .size_full()
        .bg(p.panel)
        .overflow_hidden()
        .flex_row()
        .child(left_col);

    if st.inspector_idx >= 0 && st.inspector_idx < 10 && ((st.deleted_mask >> st.inspector_idx) & 1) == 0 {
        let comp = company_at(st.inspector_idx, st.stages_packed);
        let close_i_eid = kui_ui::eid_child(root_id, "close-insp");
        if ui.was_clicked(close_i_eid) { st.inspector_idx = -1; }

        var stage_row = kui_ui::div(ui).flex_row().flex_wrap().gap(5.0);
        for si in 0..6 {
            let sv = stage_from_i64(si);
            let se_id = kui_ui::eid_index(kui_ui::eid_child(root_id, "insp-st"), si);
            if ui.was_clicked(se_id) {
                st.stages_packed = set_row_stage(st.stages_packed, st.inspector_idx, sv);
            }
            let on = comp.stage == sv;
            stage_row = stage_row.child(
                kui_ui::div(ui)
                    .id_u64(se_id)
                    .role(kgpui::Role.Button)
                    .tab_index(0)
                    .p(2.0)
                    .rounded(7.0)
                    .border_1()
                    .border_color(if on { p.blue } else { kgpui::transparent_black() })
                    .cursor_pointer()
                    .child(render_dtc_tag(ui, stage_label(ui, sv), stage_tone(sv), p)),
            );
        }

        let note_in = render_text_box(ui, kui_ui::eid_child(root_id, "insp-note-in"), st.note_buf, kui::tr(ui, "Log a call or note…", "记录通话或跟进备注…"));
        let log_btn, log_hit = kui::pro_btn(ui, str(st.id_str, "-log-note"), kui::tr(ui, "Log", "记录"), kui::ProBtnStyle.Primary, 28.0);
        if log_hit && st.note_buf.len > 0 {
            st.logged_note = st.note_buf;
            st.logged_note_row = st.inspector_idx;
            st.note_buf = [];
        }

        var notes_col = kui_ui::div(ui).flex_col().gap(8.0);
        if st.logged_note_row == st.inspector_idx && st.logged_note.len > 0 {
            notes_col = notes_col.child(
                kui_ui::div(ui).p(10.0).rounded(9.0).bg(p.card).border_1().border_color(p.line).flex_col().gap(4.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().justify_between()
                            .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(kui::pro_person_avatar(ui, "Alex Morgan", 16.0)).child(kui_ui::text_el(ui, "Alex Morgan").text_size(12.0).font_medium().text_color(p.ink)))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Just now", "刚刚")).text_size(11.0).text_color(p.faint)),
                    )
                    .child(kui_ui::text_el(ui, st.logged_note).text_size(12.0).text_color(p.text)),
            );
        }
        notes_col = notes_col.child(
            kui_ui::div(ui).p(10.0).rounded(9.0).bg(p.card).border_1().border_color(p.line).flex_col().gap(4.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().justify_between()
                        .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(kui::pro_person_avatar(ui, comp.note_author, 16.0)).child(kui_ui::text_el(ui, comp.note_author).text_size(12.0).font_medium().text_color(p.ink)))
                        .child(kui_ui::text_el(ui, comp.note_time).text_size(11.0).text_color(p.faint)),
                )
                .child(kui_ui::text_el(ui, comp.note_body).text_size(12.0).text_color(p.text)),
        );

        let prob = stage_prob(comp.stage);
        let insp_w: f32 = if compact { 250.0 } else { 300.0 };
        let inspector = kui_ui::div(ui)
            .w(insp_w)
            .flex_none()
            .h_full()
            .border_l_1()
            .border_color(p.line)
            .bg(p.panel)
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .h(44.0)
                    .px_pad(12.0)
                    .border_b_1()
                    .border_color(p.line)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(7.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Building, 14.0, p.muted))
                            .child(kui_ui::text_el(ui, comp.name).text_size(13.0).font_medium().text_color(p.strong)),
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(close_i_eid)
                            .role(kgpui::Role.Button)
                            .tab_index(0)
                            .size(26.0)
                            .rounded(6.0)
                            .hover_bg(p.hover)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .cursor_pointer()
                            .child(kui::pro_icon(ui, kui::ProIcon.Close, 13.0, p.muted)),
                    ),
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_child(root_id, "insp-scroll"))
                    .flex_1()
                    .min_h(0.0)
                    .overflow_y_scroll()
                    .p(12.0)
                    .flex_col()
                    .gap(12.0)
                    .child(
                        kui_ui::div(ui).p(11.0).rounded(10.0).bg(p.card).border_1().border_color(p.line).flex_row().items_center().gap(9.0)
                            .child(render_company_logo(ui, st.inspector_idx, 30.0, p))
                            .child(
                                kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                                    .child(kui_ui::text_el(ui, comp.name).text_size(14.0).font_semibold().text_color(p.strong).truncate())
                                    .child(kui_ui::text_el(ui, str(comp.domain, " · ", comp.category)).text_size(11.5).text_color(p.muted).truncate()),
                            )
                            .child(kui_ui::text_el(ui, str("$", fmt_thousands(comp.value))).flex_none().text_size(13.5).font_semibold().text_color(p.strong).whitespace_nowrap()),
                    )
                    .child(
                        kui_ui::div(ui).flex_col().gap(6.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Pipeline stage", "商机阶段")).text_size(11.5).font_medium().text_color(p.muted))
                            .child(stage_row),
                    )
                    .child(
                        kui_ui::div(ui).p(10.0).rounded(10.0).bg(p.card).border_1().border_color(p.line).flex_col().gap(8.0)
                            .child(
                                kui_ui::div(ui).flex_row().items_center().justify_between().gap(8.0)
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Primary contact", "主要联系人")).text_size(11.5).text_color(p.muted))
                                    .child(kui_ui::div(ui).flex_row().items_center().gap(5.0).child(kui::pro_person_avatar(ui, comp.contact, 16.0)).child(kui_ui::text_el(ui, comp.contact).text_size(12.0).font_medium().text_color(p.ink))),
                            )
                            .child(
                                kui_ui::div(ui).flex_row().items_center().justify_between().gap(8.0)
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Account owner", "客户负责人")).text_size(11.5).text_color(p.muted))
                                    .child(kui_ui::div(ui).flex_row().items_center().gap(5.0).child(kui::pro_person_avatar(ui, comp.owner, 16.0)).child(kui_ui::text_el(ui, comp.owner).text_size(12.0).text_color(p.ink))),
                            )
                            .child(
                                kui_ui::div(ui).flex_row().items_center().justify_between().gap(8.0)
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Next activity", "下一步跟进")).text_size(11.5).text_color(p.muted))
                                    .child(kui_ui::text_el(ui, comp.next_step).text_size(12.0).text_color(p.ink).truncate()),
                            )
                            .child(
                                kui_ui::div(ui).flex_col().gap(5.0)
                                    .child(
                                        kui_ui::div(ui).flex_row().items_center().justify_between()
                                            .child(kui_ui::text_el(ui, kui::tr(ui, "Win probability", "赢单概率")).text_size(11.5).text_color(p.muted))
                                            .child(kui::pro_badge(ui, str(prob, "%"), kui::ProTone.Blue, true)),
                                    )
                                    .child(kui::pro_spring_bar(ui, prob / 100.0, p.blue, 5.0)),
                            ),
                    )
                    .child(
                        kui_ui::div(ui).flex_col().gap(8.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Activity & notes", "跟进动态与备注")).text_size(11.5).font_medium().text_color(p.muted))
                            .child(
                                kui_ui::div(ui).flex_row().items_center().gap(6.0)
                                    .child(kui_ui::div(ui).flex_1().min_w(0.0).h(28.0).px_pad(8.0).rounded(7.0).bg(p.card).border_1().border_color(p.line).flex_row().items_center().child(note_in))
                                    .child(log_btn),
                            )
                            .child(notes_col),
                    ),
            );
        split = split.child(inspector);
    }

    // Saved-view popover
    if st.saved_view_menu_open {
        var pop = kui_ui::div(ui)
            .absolute()
            .top(40.0)
            .left(54.0)
            .w(188.0)
            .p(4.0)
            .rounded(11.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .flex_col()
            .gap(1.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Saved views", "已保存视图")).px_pad(10.0).py_pad(5.0).text_size(11.5).font_medium().text_color(p.faint));
        for si in 0..4 {
            let opt_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "sv-opt"), si);
            if ui.was_clicked(opt_eid) {
                st.saved_view_idx = si;
                st.saved_view_menu_open = false;
            }
            let chk = st.saved_view_idx == si;
            var item = kui_ui::div(ui)
                .id_u64(opt_eid)
                .role(kgpui::Role.MenuItem)
                .tab_index(0)
                .h(28.0)
                .px_pad(10.0)
                .rounded(7.0)
                .bg(if chk { p.select } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .justify_between()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, saved_view_name(si)).text_size(12.5).text_color(if chk { p.ink } else { p.text }));
            if chk { item = item.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
            pop = pop.child(item);
        }
        split = split.child(pop);
    }

    // All-views / Display menu popover
    if st.all_views_menu_open {
        let av_tb = kui_ui::eid_child(root_id, "av-tb");
        let av_t = kui_ui::eid_child(root_id, "av-tbl");
        let av_b = kui_ui::eid_child(root_id, "av-brd");
        if ui.was_clicked(av_tb) { st.toolbar_open = !st.toolbar_open; st.all_views_menu_open = false; }
        if ui.was_clicked(av_t) { st.display_mode = CrmDisplayMode.Table; st.all_views_menu_open = false; }
        if ui.was_clicked(av_b) { st.display_mode = CrmDisplayMode.Board; st.all_views_menu_open = false; }

        let pop = kui_ui::div(ui)
            .absolute()
            .top(78.0)
            .left(34.0)
            .w(212.0)
            .p(4.0)
            .rounded(11.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .flex_col()
            .gap(1.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Display & filters", "显示与筛选")).px_pad(10.0).py_pad(5.0).text_size(11.5).font_medium().text_color(p.faint))
            .child(
                kui_ui::div(ui).id_u64(av_tb).h(28.0).px_pad(10.0).rounded(7.0).hover_bg(p.hover).flex_row().items_center().justify_between().cursor_pointer()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Stage filters & search", "阶段筛选与搜索")).text_size(12.5).text_color(p.ink))
                    .when(st.toolbar_open) { it.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)) },
            )
            .child(
                kui_ui::div(ui).id_u64(av_t).h(28.0).px_pad(10.0).rounded(7.0).hover_bg(p.hover).flex_row().items_center().justify_between().cursor_pointer()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Spreadsheet table", "电子表格视图")).text_size(12.5).text_color(p.ink))
                    .when(st.display_mode == CrmDisplayMode.Table) { it.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)) },
            )
            .child(
                kui_ui::div(ui).id_u64(av_b).h(28.0).px_pad(10.0).rounded(7.0).hover_bg(p.hover).flex_row().items_center().justify_between().cursor_pointer()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Pipeline board", "商机管道看板")).text_size(12.5).text_color(p.ink))
                    .when(st.display_mode == CrmDisplayMode.Board) { it.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)) },
            );
        split = split.child(pop);
    }

    let navs = crm_nav_items(ui);
    let shell, next_nav = kui::render_app_shell(ui, str(st.id_str, "-shell"), "Acme", navs, st.active_nav, st.sidebar_open, split, false);
    if next_nav >= 0 && next_nav != st.active_nav {
        st.active_nav = next_nav;
        if next_nav == 1 { st.active_view = CrmView.Companies; }
        else if next_nav == 2 { st.active_view = CrmView.Contacts; }
        else if next_nav == 3 || next_nav == 5 { st.active_view = CrmView.Deals; }
        else if next_nav == 6 { st.active_view = CrmView.Renewals; }
    }
    shell
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:crm");
    let sid2 = kui_ui::eid_child(sid, "s2");
    let sid3 = kui_ui::eid_child(sid, "s3");
    let q_id = kui_ui::eid_child(sid, "q");
    let nb_id = kui_ui::eid_child(sid, "nb");
    let ln_id = kui_ui::eid_child(sid, "ln");

    var st = new("crm");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            let v = r.int_val;
            st.active_view = view_from_i64(v & 3);
            st.display_mode = if ((v >> 2) & 1) != 0 { CrmDisplayMode.Board } else { CrmDisplayMode.Table };
            st.stage_filter = ((v >> 3) & 7) - 1;
            st.toolbar_open = ((v >> 6) & 1) != 0;
            st.saved_view_idx = (v >> 7) & 3;
            st.saved_view_menu_open = ((v >> 9) & 1) != 0;
            st.all_views_menu_open = ((v >> 10) & 1) != 0;
            st.starred = ((v >> 11) & 1) != 0;
            st.inspector_idx = ((v >> 12) & 15) - 1;
            st.picker_row = ((v >> 16) & 15) - 1;
            st.logged_note_row = ((v >> 20) & 15) - 1;
            st.active_nav = (v >> 24) & 15;
            st.sidebar_open = !r.bool_val;
        }
    }
    {
        let r2 .= ui.state_of(sid2);
        if r2.initialized { st.stages_packed = r2.int_val; }
    }
    {
        let r3 .= ui.state_of(sid3);
        if r3.initialized {
            st.selected_mask = r3.int_val & 0x3FF;
            st.deleted_mask = (r3.int_val >> 10) & 0x3FF;
        }
    }
    st.search_buf = ui.read_text_state(q_id, "");
    st.note_buf = ui.read_text_state(nb_id, "");
    st.logged_note = ui.read_text_state(ln_id, "");

    let el = st.render(ui);

    ui.write_text_state(q_id, st.search_buf);
    ui.write_text_state(nb_id, st.note_buf);
    ui.write_text_state(ln_id, st.logged_note);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = (view_to_i64(st.active_view) & 3)
            | (if st.display_mode == CrmDisplayMode.Board { 1 << 2 } else { 0 })
            | (((st.stage_filter + 1) & 7) << 3)
            | (if st.toolbar_open { 1 << 6 } else { 0 })
            | ((st.saved_view_idx & 3) << 7)
            | (if st.saved_view_menu_open { 1 << 9 } else { 0 })
            | (if st.all_views_menu_open { 1 << 10 } else { 0 })
            | (if st.starred { 1 << 11 } else { 0 })
            | (((st.inspector_idx + 1) & 15) << 12)
            | (((st.picker_row + 1) & 15) << 16)
            | (((st.logged_note_row + 1) & 15) << 20)
            | ((st.active_nav & 15) << 24);
        r.bool_val = !st.sidebar_open;
    }
    {
        let r2 .= ui.state_of(sid2);
        r2.initialized = true;
        r2.int_val = st.stages_packed;
    }
    {
        let r3 .= ui.state_of(sid3);
        r3.initialized = true;
        r3.int_val = (st.selected_mask & 0x3FF) | ((st.deleted_mask & 0x3FF) << 10);
    }
    el
}
