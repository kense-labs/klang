// Crm — Company & Pipeline CRM workspace with saved-view breadcrumbs, view tabs
// (Company CRM, Deals, Contacts, Renewals), inline editable spreadsheet with Category/Owner/Stage
// pickers, dynamic row composer, column sorting, 32-step undo/redo history, pipeline board mode,
// KPI summary metrics, loading skeletons, 4 per-view empty states, keyboard navigation, and a
// drag-resizable right-hand Account & Deal Inspector with per-company activity notes inside AppShell.
// Source-to-source pure-K port of KUI registry/src/components/crm.rs.

namespace kui_crm;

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
import primitives.clipboard;
import components.pro_chrome;
import components.app_shell;

// Screen-specific Hugeicons Free (MIT) & brand mark inner SVG paths from reference spec.
const ICON_NEW_VIEW: const u8[:] = "<path d=\"M4 12.0005L4 14.5446C4 17.7896 4 19.4122 4.88607 20.5111C5.06508 20.7331 5.26731 20.9354 5.48933 21.1144C6.58831 22.0005 8.21082 22.0005 11.4558 22.0005C12.1614 22.0005 12.5141 22.0005 12.8372 21.8865C12.9044 21.8627 12.9702 21.8355 13.0345 21.8047C13.3436 21.6569 13.593 21.4075 14.0919 20.9086L18.8284 16.172C19.4065 15.594 19.6955 15.3049 19.8478 14.9374C20 14.5699 20 14.1611 20 13.3436V10.0005C20 6.22922 20 4.34361 18.8284 3.17203C17.7693 2.11287 16.1265 2.01125 13.0345 2.0015M13 21.5005V21.0005C13 18.172 13 16.7578 13.8787 15.8791C14.7574 15.0005 16.1716 15.0005 19 15.0005H19.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M12 5.99954H4M8 1.99954V9.99954\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const ICON_ALL_VIEWS: const u8[:] = "<path d=\"M3.88884 9.66294C4.39329 10 5.09552 10 6.49998 10C7.90445 10 8.60668 10 9.11113 9.66294C9.32951 9.51702 9.51701 9.32952 9.66292 9.11114C9.99998 8.60669 9.99998 7.90446 9.99998 6.5C9.99998 5.09554 9.99998 4.39331 9.66292 3.88886C9.51701 3.67048 9.32951 3.48298 9.11113 3.33706C8.60668 3 7.90445 3 6.49998 3C5.09552 3 4.39329 3 3.88884 3.33706C3.67046 3.48298 3.48296 3.67048 3.33705 3.88886C2.99998 4.39331 2.99998 5.09554 2.99998 6.5C2.99998 7.90446 2.99998 8.60669 3.33705 9.11114C3.48296 9.32952 3.67046 9.51702 3.88884 9.66294Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M14.8888 9.66294C15.3933 10 16.0955 10 17.5 10C18.9044 10 19.6067 10 20.1111 9.66294C20.3295 9.51702 20.517 9.32952 20.6629 9.11114C21 8.60669 21 7.90446 21 6.5C21 5.09554 21 4.39331 20.6629 3.88886C20.517 3.67048 20.3295 3.48298 20.1111 3.33706C19.6067 3 18.9044 3 17.5 3C16.0955 3 15.3933 3 14.8888 3.33706C14.6705 3.48298 14.483 3.67048 14.337 3.88886C14 4.39331 14 5.09554 14 6.5C14 7.90446 14 8.60669 14.337 9.11114C14.483 9.32952 14.6705 9.51702 14.8888 9.66294Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M3.88884 20.6629C4.39329 21 5.09552 21 6.49998 21C7.90445 21 8.60668 21 9.11113 20.6629C9.32951 20.517 9.51701 20.3295 9.66292 20.1111C9.99998 19.6067 9.99998 18.9045 9.99998 17.5C9.99998 16.0955 9.99998 15.3933 9.66292 14.8889C9.51701 14.6705 9.32951 14.483 9.11113 14.3371C8.60668 14 7.90445 14 6.49998 14C5.09552 14 4.39329 14 3.88884 14.3371C3.67046 14.483 3.48296 14.6705 3.33705 14.8889C2.99998 15.3933 2.99998 16.0955 2.99998 17.5C2.99998 18.9045 2.99998 19.6067 3.33705 20.1111C3.48296 20.3295 3.67046 20.517 3.88884 20.6629Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M14.8888 20.6629C15.3933 21 16.0955 21 17.5 21C18.9044 21 19.6067 21 20.1111 20.6629C20.3295 20.517 20.517 20.3295 20.6629 20.1111C21 19.6067 21 18.9045 21 17.5C21 16.0955 21 15.3933 20.6629 14.8889C20.517 14.6705 20.3295 14.483 20.1111 14.3371C19.6067 14 18.9044 14 17.5 14C16.0955 14 15.3933 14 14.8888 14.3371C14.6705 14.483 14.483 14.6705 14.337 14.8889C14 15.3933 14 16.0955 14 17.5C14 18.9045 14 19.6067 14.337 20.1111C14.483 20.3295 14.6705 20.517 14.8888 20.6629Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const ICON_COL_TEXT: const u8[:] = "<path d=\"M3 3H21\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M3 9H11\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M3 15H21\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M3 21H11\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const ICON_COL_TAG: const u8[:] = "<circle cx=\"17.5\" cy=\"6.5\" r=\"1.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></circle><path d=\"M2.77423 11.1439C1.77108 12.2643 1.7495 13.9546 2.67016 15.1437C4.49711 17.5033 6.49674 19.5029 8.85633 21.3298C10.0454 22.2505 11.7357 22.2289 12.8561 21.2258C15.8979 18.5022 18.6835 15.6559 21.3719 12.5279C21.6377 12.2187 21.8039 11.8397 21.8412 11.4336C22.0062 9.63798 22.3452 4.46467 20.9403 3.05974C19.5353 1.65481 14.362 1.99377 12.5664 2.15876C12.1603 2.19608 11.7813 2.36233 11.472 2.62811C8.34412 5.31646 5.49781 8.10211 2.77423 11.1439Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M7.00002 14.0002L10 17.0002\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const ICON_COL_STAGE: const u8[:] = "<path d=\"M12 21C15.7497 21 17.6246 21 18.9389 20.0451C19.3634 19.7367 19.7367 19.3634 20.0451 18.9389C21 17.6246 21 15.7497 21 12C21 8.25027 21 6.3754 20.0451 5.06107C19.7367 4.6366 19.3634 4.26331 18.9389 3.95491C17.6246 3 15.7497 3 12 3C8.25027 3 6.3754 3 5.06107 3.95491C4.6366 4.26331 4.26331 4.6366 3.95491 5.06107C3 6.3754 3 8.25027 3 12C3 15.7497 3 17.6246 3.95491 18.9389C4.26331 19.3634 4.6366 19.7367 5.06107 20.0451C6.3754 21 8.25027 21 12 21Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M12 7V11M17 7V17M7 7V14\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const ICON_STAR_FILLED: const u8[:] = "<path fill=\"currentColor\" d=\"M13.7276 3.44418L15.4874 6.99288C15.7274 7.48687 16.3673 7.9607 16.9073 8.05143L20.0969 8.58575C22.1367 8.92853 22.6167 10.4206 21.1468 11.8925L18.6671 14.3927C18.2471 14.8161 18.0172 15.6327 18.1471 16.2175L18.8571 19.3125C19.417 21.7623 18.1271 22.71 15.9774 21.4296L12.9877 19.6452C12.4478 19.3226 11.5579 19.3226 11.0079 19.6452L8.01827 21.4296C5.8785 22.71 4.57865 21.7522 5.13859 19.3125L5.84851 16.2175C5.97849 15.6327 5.74852 14.8161 5.32856 14.3927L2.84884 11.8925C1.389 10.4206 1.85895 8.92853 3.89872 8.58575L7.08837 8.05143C7.61831 7.9607 8.25824 7.48687 8.49821 6.99288L10.258 3.44418C11.2179 1.51861 12.7777 1.51861 13.7276 3.44418Z\"></path>";
const ICON_REDO: const u8[:] = "<path d=\"M13 6H8.5C6.01472 6 4 8.01472 4 10.5C4 12.9853 6.01472 15 8.5 15H20\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M17 12C17 12 19.9999 14.2095 20 15C20.0001 15.7906 17 18 17 18\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

const MARK_HUBSPOT: const u8[:] = "<path fill=\"currentColor\" d=\"M18.164 7.93V5.084a2.198 2.198 0 001.267-1.978v-.067A2.2 2.2 0 0017.238.845h-.067a2.2 2.2 0 00-2.193 2.193v.067a2.196 2.196 0 001.252 1.973l.013.006v2.852a6.22 6.22 0 00-2.969 1.31l.012-.01-7.828-6.095A2.497 2.497 0 104.3 4.656l-.012.006 7.697 5.991a6.176 6.176 0 00-1.038 3.446c0 1.343.425 2.588 1.147 3.607l-.013-.02-2.342 2.343a1.968 1.968 0 00-.58-.095h-.002a2.033 2.033 0 102.033 2.033 1.978 1.978 0 00-.1-.595l.005.014 2.317-2.317a6.247 6.247 0 104.782-11.134l-.036-.005zm-.964 9.378a3.206 3.206 0 113.215-3.207v.002a3.206 3.206 0 01-3.207 3.207z\"></path>";
const MARK_STRIPE: const u8[:] = "<path fill=\"currentColor\" d=\"M13.976 9.15c-2.172-.806-3.356-1.426-3.356-2.409 0-.831.683-1.305 1.901-1.305 2.227 0 4.515.858 6.09 1.631l.89-5.494C18.252.975 15.697 0 12.165 0 9.667 0 7.589.654 6.104 1.872 4.56 3.147 3.757 4.992 3.757 7.218c0 4.039 2.467 5.76 6.476 7.219 2.585.92 3.445 1.574 3.445 2.583 0 .98-.84 1.545-2.354 1.545-1.875 0-4.965-.921-6.99-2.109l-.9 5.555C5.175 22.99 8.385 24 11.714 24c2.641 0 4.843-.624 6.328-1.813 1.664-1.305 2.525-3.236 2.525-5.732 0-4.128-2.524-5.851-6.594-7.305h.003z\"></path>";
const MARK_AIRTABLE: const u8[:] = "<path fill=\"currentColor\" d=\"M11.992 1.966c-.434 0-.87.086-1.28.257L1.779 5.917c-.503.208-.49.908.012 1.116l8.982 3.558a3.266 3.266 0 0 0 2.454 0l8.982-3.558c.503-.196.503-.908.012-1.116l-8.957-3.694a3.255 3.255 0 0 0-1.272-.257zM23.4 8.056a.589.589 0 0 0-.222.045l-10.012 3.877a.612.612 0 0 0-.38.564v8.896a.6.6 0 0 0 .821.552L23.62 18.1a.583.583 0 0 0 .38-.551V8.653a.6.6 0 0 0-.6-.596zM.676 8.095a.644.644 0 0 0-.48.19C.086 8.396 0 8.53 0 8.69v8.355c0 .442.515.737.908.54l6.27-3.006.307-.147 2.969-1.436c.466-.22.43-.908-.061-1.092L.883 8.138a.57.57 0 0 0-.207-.044z\"></path>";
const MARK_NOTION: const u8[:] = "<path fill=\"currentColor\" d=\"M4.459 4.208c.746.606 1.026.56 2.428.466l13.215-.793c.28 0 .047-.28-.046-.326L17.86 1.968c-.42-.326-.981-.7-2.055-.607L3.01 2.295c-.466.046-.56.28-.374.466zm.793 3.08v13.904c0 .747.373 1.027 1.214.98l14.523-.84c.841-.046.935-.56.935-1.167V6.354c0-.606-.233-.933-.748-.887l-15.177.887c-.56.047-.747.327-.747.933zm14.337.745c.093.42 0 .84-.42.888l-.7.14v10.264c-.608.327-1.168.514-1.635.514-.748 0-.935-.234-1.495-.933l-4.577-7.186v6.952L12.21 19s0 .84-1.168.84l-3.222.186c-.093-.186 0-.653.327-.746l.84-.233V9.854L7.822 9.76c-.094-.42.14-1.026.793-1.073l3.456-.233 4.764 7.279v-6.44l-1.215-.139c-.093-.514.28-.887.747-.933zM1.936 1.035l13.31-.98c1.634-.14 2.055-.047 3.082.7l4.249 2.986c.7.513.934.653.934 1.213v16.378c0 1.026-.373 1.634-1.68 1.726l-15.458.934c-.98.047-1.448-.093-1.962-.747l-3.129-4.06c-.56-.747-.793-1.306-.793-1.96V2.667c0-.839.374-1.54 1.447-1.632z\"></path>";
const MARK_LINEAR: const u8[:] = "<path fill=\"currentColor\" d=\"M2.886 4.18A11.982 11.982 0 0 1 11.99 0C18.624 0 24 5.376 24 12.009c0 3.64-1.62 6.903-4.18 9.105L2.887 4.18ZM1.817 5.626l16.556 16.556c-.524.33-1.075.62-1.65.866L.951 7.277c.247-.575.537-1.126.866-1.65ZM.322 9.163l14.515 14.515c-.71.172-1.443.282-2.195.322L0 11.358a12 12 0 0 1 .322-2.195Zm-.17 4.862 9.823 9.824a12.02 12.02 0 0 1-9.824-9.824Z\"></path>";
const MARK_FIGMA: const u8[:] = "<path fill=\"currentColor\" d=\"M15.852 8.981h-4.588V0h4.588c2.476 0 4.49 2.014 4.49 4.49s-2.014 4.491-4.49 4.491zM12.735 7.51h3.117c1.665 0 3.019-1.355 3.019-3.019s-1.355-3.019-3.019-3.019h-3.117V7.51zm0 1.471H8.148c-2.476 0-4.49-2.014-4.49-4.49S5.672 0 8.148 0h4.588v8.981zm-4.587-7.51c-1.665 0-3.019 1.355-3.019 3.019s1.354 3.02 3.019 3.02h3.117V1.471H8.148zm4.587 15.019H8.148c-2.476 0-4.49-2.014-4.49-4.49s2.014-4.49 4.49-4.49h4.588v8.98zM8.148 8.981c-1.665 0-3.019 1.355-3.019 3.019s1.355 3.019 3.019 3.019h3.117V8.981H8.148zM8.172 24c-2.489 0-4.515-2.014-4.515-4.49s2.014-4.49 4.49-4.49h4.588v4.441c0 2.503-2.047 4.539-4.563 4.539zm-.024-7.51a3.023 3.023 0 0 0-3.019 3.019c0 1.665 1.365 3.019 3.044 3.019 1.705 0 3.093-1.376 3.093-3.068v-2.97H8.148zm7.704 0h-.098c-2.476 0-4.49-2.014-4.49-4.49s2.014-4.49 4.49-4.49h.098c2.476 0 4.49 2.014 4.49 4.49s-2.014 4.49-4.49 4.49zm-.097-7.509c-1.665 0-3.019 1.355-3.019 3.019s1.355 3.019 3.019 3.019h.098c1.665 0 3.019-1.355 3.019-3.019s-1.355-3.019-3.019-3.019h-.098z\"></path>";
const MARK_SHOPIFY: const u8[:] = "<path fill=\"currentColor\" d=\"M15.337 23.979l7.216-1.561s-2.604-17.613-2.625-17.73c-.018-.116-.114-.192-.211-.192s-1.929-.136-1.929-.136-1.275-1.274-1.439-1.411c-.045-.037-.075-.057-.121-.074l-.914 21.104h.023zM11.71 11.305s-.81-.424-1.774-.424c-1.447 0-1.504.906-1.504 1.141 0 1.232 3.24 1.715 3.24 4.629 0 2.295-1.44 3.76-3.406 3.76-2.354 0-3.54-1.465-3.54-1.465l.646-2.086s1.245 1.066 2.28 1.066c.675 0 .975-.545.975-.932 0-1.619-2.654-1.694-2.654-4.359-.034-2.237 1.571-4.416 4.827-4.416 1.257 0 1.875.361 1.875.361l-.945 2.715-.02.01zM11.17.83c.136 0 .271.038.405.135-.984.465-2.064 1.639-2.508 3.992-.656.213-1.293.405-1.889.578C7.697 3.75 8.951.84 11.17.84V.83zm1.235 2.949v.135c-.754.232-1.583.484-2.394.736.466-1.777 1.333-2.645 2.085-2.971.193.501.309 1.176.309 2.1zm.539-2.234c.694.074 1.141.867 1.429 1.755-.349.114-.735.231-1.158.366v-.252c0-.752-.096-1.371-.271-1.871v.002zm2.992 1.289c-.02 0-.06.021-.078.021s-.289.075-.714.21c-.423-1.233-1.176-2.37-2.508-2.37h-.115C12.135.209 11.669 0 11.265 0 8.159 0 6.675 3.877 6.21 5.846c-1.194.365-2.063.636-2.16.674-.675.213-.694.232-.772.87-.075.462-1.83 14.063-1.83 14.063L15.009 24l.927-21.166z\"></path>";
const MARK_VERCEL: const u8[:] = "<path fill=\"currentColor\" d=\"m12 1.608 12 20.784H0Z\"></path>";
const MARK_CLICKUP: const u8[:] = "<path fill=\"currentColor\" d=\"M2 18.439l3.69-2.828c1.961 2.56 4.044 3.739 6.363 3.739 2.307 0 4.33-1.166 6.203-3.704L22 18.405C19.298 22.065 15.941 24 12.053 24 8.178 24 4.788 22.078 2 18.439zM12.04 6.15l-6.568 5.66-3.036-3.52L12.055 0l9.543 8.296-3.05 3.509z\"></path>";
const MARK_WEBFLOW: const u8[:] = "<path fill=\"currentColor\" d=\"m24 4.515-7.658 14.97H9.149l3.205-6.204h-.144C9.566 16.713 5.621 18.973 0 19.485v-6.118s3.596-.213 5.71-2.435H0V4.515h6.417v5.278l.144-.001 2.622-5.277h4.854v5.244h.144l2.72-5.244H24Z\"></path>";

const MAX_COMPANIES: i64 = 32;
const MAX_UNDO_STEPS: i64 = 32;

// --- Public Domain Types ---

enum CrmView { Companies, Deals, Contacts, Renewals }
enum CrmDisplayMode { Table, Board }
enum CrmStage { New, Qualified, Proposal, Negotiation, Won, Lost }
enum CrmStageFilter { All, Stage { stage: CrmStage } }
enum SortDir { Asc, Desc }
enum TagTone { Blue, Violet, Pink, Red, Green, Amber, Gray }
enum CellPickerKind { Category, Owner, Stage }

enum CrmEventKind {
    Navigate,
    ViewChanged,
    DisplayModeChanged,
    CompanySelected,
    StageChanged,
    CellEdited,
    RowAdded,
    AddRequested,
    RowsDeleted,
    NoteAdded,
    FavoriteToggled,
}

struct CrmEvent {
    kind: CrmEventKind = CrmEventKind.Navigate,
    company_id: u8[..32] = [],
    column: u8[..24] = [],
    value: u8[..128] = [],
    view: CrmView = CrmView.Companies,
    display_mode: CrmDisplayMode = CrmDisplayMode.Table,
    stage: CrmStage = CrmStage.New,
    flag: bool = false,
    deleted_count: i64 = 0,
    deleted_ids: u8[..32][..12] = [],
}

struct CrmActivityNote {
    author: u8[..32] = [],
    summary: u8[..128] = [],
    timestamp: u8[..24] = [],
}

struct CrmCompany {
    id: u8[..32] = [],
    name: u8[..48] = [],
    category: u8[..32] = [],
    domain: u8[..48] = [],
    owner: u8[..32] = [],
    value: i64 = 0,
    stage: CrmStage = CrmStage.New,
    contact: u8[..32] = [],
    contact_email: u8[..48] = [],
    contact_role: u8[..40] = [],
    last_contact: u8[..24] = [],
    next_step: u8[..48] = [],
    renewal_date: u8[..24] = [],
    notes: CrmActivityNote[..8] = [],
}

struct PipelineMetrics {
    total_pipeline: i64 = 0,
    weighted_forecast: i64 = 0,
    closed_won: i64 = 0,
    active_count: i64 = 0,
}

// Heap-backed undo/redo snapshot pool keeps CrmScreen value-sized for previews[16]
// while supporting up to 32 full multi-company snapshots per independent CrmScreen instance.
struct CrmUndoEntry {
    session: i64 = 0,
    is_redo: bool = false,
    start: i64 = 0,
    count: i64 = 0,
}

root struct CrmUndoPool {
    next_session: i64 = 1,
    entries: CrmUndoEntry[>..] = [],
    rows: CrmCompany[>..] = [],
}

var undo_pool: CrmUndoPool = CrmUndoPool { .. };

struct CrmScreen {
    id_str: const u8[:] = "crm",
    shell: kui::AppShell = kui::AppShell { id_str: "crm-shell", .. },
    workspace: u8[..48] = [],
    user_name: u8[..48] = [],
    user_email: u8[..64] = [],
    standalone: bool = false,
    loading: bool = false,
    empty: bool = false,
    active_view: CrmView = CrmView.Companies,
    display_mode: CrmDisplayMode = CrmDisplayMode.Table,
    stage_filter: CrmStageFilter = CrmStageFilter.All,
    toolbar_open: bool = false,
    composer_open: bool = false,
    saved_view: u8[..48] = [],
    saved_view_menu_open: bool = false,
    all_views_menu_open: bool = false,
    starred: bool = false,
    companies: CrmCompany[..32] = [],
    undo_session: i64 = 0,
    undo_len: i64 = 0,
    redo_len: i64 = 0,
    selected_rows: u8[..32][..32] = [],
    has_active_cell: bool = false,
    active_row: i64 = 0,
    active_col: i64 = 0,
    has_editing_cell: bool = false,
    editing_row: i64 = 0,
    editing_col: i64 = 0,
    editing_just_started: bool = false,
    has_picker_cell: bool = false,
    picker_row: i64 = 0,
    picker_col: i64 = 0,
    picker_kind: CellPickerKind = CellPickerKind.Stage,
    has_sort: bool = false,
    sort_col: i64 = 0,
    sort_dir: SortDir = SortDir.Asc,
    has_inspector: bool = false,
    inspector_id: u8[..32] = [],
    composer_stage: CrmStage = CrmStage.Qualified,
    composer_owner_idx: i64 = 0,
    cell_ed: kui::Editor = kui::Editor { id: 0, .. },
    search_ed: kui::Editor = kui::Editor { id: 0, .. },
    new_name_ed: kui::Editor = kui::Editor { id: 0, .. },
    new_domain_ed: kui::Editor = kui::Editor { id: 0, .. },
    new_value_ed: kui::Editor = kui::Editor { id: 0, .. },
    note_ed: kui::Editor = kui::Editor { id: 0, .. },
    editors_init: bool = false,
    measured_width: f32 = 900.0,
    boot_at: f64 = 0.0,
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    toast_msg: u8[..96] = [],
    events: CrmEvent[..8] = [],
}

// --- Fixed-capacity string & utility helpers ---

fn set24(dst: u8[..24]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 24) { dst.push(s[i]); } }
fn set32(dst: u8[..32]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 32) { dst.push(s[i]); } }
fn set40(dst: u8[..40]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 40) { dst.push(s[i]); } }
fn set48(dst: u8[..48]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 48) { dst.push(s[i]); } }
fn set64(dst: u8[..64]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 64) { dst.push(s[i]); } }
fn set96(dst: u8[..96]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 96) { dst.push(s[i]); } }
fn set128(dst: u8[..128]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 128) { dst.push(s[i]); } }

fn buf32(s: const u8[:]) -> u8[..32] { var b: u8[..32] = []; set32(b, s); b }

fn trim_ws(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    var b: i64 = s.len;
    while a < b && (s[a] == ' ' || s[a] == '\t' || s[a] == '\r' || s[a] == '\n') { a += 1; }
    while b > a && (s[b - 1] == ' ' || s[b - 1] == '\t' || s[b - 1] == '\r' || s[b - 1] == '\n') { b -= 1; }
    s[a..b]
}

fn ascii_lower(b: u8) -> u8 {
    if b >= 'A' && b <= 'Z' { return b + 32; }
    b
}

fn eq_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if ascii_lower(a[i]) != ascii_lower(b[i]) { return false; }
    }
    true
}

fn cmp_ci(a: const u8[:], b: const u8[:]) -> i64 {
    let n = min(a.len, b.len);
    for i in 0..n {
        let ca = ascii_lower(a[i]);
        let cb = ascii_lower(b[i]);
        if ca < cb { return -1; }
        if ca > cb { return 1; }
    }
    if a.len < b.len { return -1; }
    if a.len > b.len { return 1; }
    0
}

fn cmp_bytes(a: const u8[:], b: const u8[:]) -> i64 {
    let n = min(a.len, b.len);
    for i in 0..n {
        if a[i] < b[i] { return -1; }
        if a[i] > b[i] { return 1; }
    }
    if a.len < b.len { return -1; }
    if a.len > b.len { return 1; }
    0
}

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn fract_f32(v: f32) -> f32 {
    let fl = (v as i64) as f32;
    let r = v - fl;
    if r < 0.0 { r + 1.0 } else { r }
}

// --- Enum & Domain Methods ---

fn view_all() -> CrmView[4] {
    [CrmView.Companies, CrmView.Deals, CrmView.Contacts, CrmView.Renewals]
}

fn as_id(v: CrmView) -> const u8[:] {
    match v {
        Companies => "companies",
        Deals => "deals",
        Contacts => "contacts",
        Renewals => "renewals",
    }
}

fn label(v: CrmView, ui: const kui_ui::Ui&) -> const u8[:] {
    match v {
        Companies => kui::tr(ui, "Company CRM", "客户台账"),
        Deals => kui::tr(ui, "Deals", "商机"),
        Contacts => kui::tr(ui, "Contacts", "联系人"),
        Renewals => kui::tr(ui, "Renewals", "续约"),
    }
}

fn view_to_i64(v: CrmView) -> i64 {
    match v { Companies => 0, Deals => 1, Contacts => 2, Renewals => 3 }
}

fn stage_all() -> CrmStage[6] {
    [CrmStage.New, CrmStage.Qualified, CrmStage.Proposal, CrmStage.Negotiation, CrmStage.Won, CrmStage.Lost]
}

fn as_str(s: CrmStage) -> const u8[:] {
    match s {
        New => "New",
        Qualified => "Qualified",
        Proposal => "Proposal",
        Negotiation => "Negotiation",
        Won => "Won",
        Lost => "Lost",
    }
}

fn label(s: CrmStage, ui: const kui_ui::Ui&) -> const u8[:] {
    match s {
        New => kui::tr(ui, "New", "新建"),
        Qualified => kui::tr(ui, "Qualified", "已验证"),
        Proposal => kui::tr(ui, "Proposal", "方案报价"),
        Negotiation => kui::tr(ui, "Negotiation", "商务谈判"),
        Won => kui::tr(ui, "Won", "已赢单"),
        Lost => kui::tr(ui, "Lost", "已输单"),
    }
}

fn probability(s: CrmStage) -> i64 {
    match s {
        New => 15,
        Qualified => 35,
        Proposal => 60,
        Negotiation => 80,
        Won => 100,
        Lost => 0,
    }
}

fn stage_parse(input: const u8[:]) -> CrmStage, bool {
    let t = trim_ws(input);
    if eq_ci(t, "new") || eq_ci(t, "lead") { return CrmStage.New, true; }
    if eq_ci(t, "qualified") { return CrmStage.Qualified, true; }
    if eq_ci(t, "proposal") { return CrmStage.Proposal, true; }
    if eq_ci(t, "negotiation") { return CrmStage.Negotiation, true; }
    if eq_ci(t, "won") || eq_ci(t, "closed won") { return CrmStage.Won, true; }
    if eq_ci(t, "lost") || eq_ci(t, "closed lost") { return CrmStage.Lost, true; }
    return CrmStage.New, false;
}

fn tag_tone(s: CrmStage) -> TagTone {
    match s {
        New => TagTone.Gray,
        Qualified => TagTone.Blue,
        Proposal => TagTone.Violet,
        Negotiation => TagTone.Amber,
        Won => TagTone.Green,
        Lost => TagTone.Red,
    }
}

fn sort_rank(s: CrmStage) -> i64 {
    match s {
        New => 0,
        Qualified => 1,
        Proposal => 2,
        Negotiation => 3,
        Won => 4,
        Lost => 5,
    }
}

fn stage_filter_all() -> CrmStageFilter { CrmStageFilter.All }
fn stage_filter(s: CrmStage) -> CrmStageFilter { CrmStageFilter.Stage { stage: s } }

fn stage_filter_is_all(f: CrmStageFilter) -> bool {
    match f { All => true, Stage _ => false }
}

fn stage_filter_matches(f: CrmStageFilter, s: CrmStage) -> bool {
    match f {
        All => true,
        Stage st => st.stage == s,
    }
}

fn stage_filter_eq_stage(f: CrmStageFilter, s: CrmStage) -> bool {
    match f {
        All => false,
        Stage st => st.stage == s,
    }
}

fn stage_filter_key(f: CrmStageFilter) -> i64 {
    match f {
        All => 0,
        Stage st => sort_rank(st.stage) + 1,
    }
}

fn category_tone(category: const u8[:]) -> TagTone {
    let t = trim_ws(category);
    if eq_ci(t, "planning") || eq_ci(t, "crm") { return TagTone.Blue; }
    if eq_ci(t, "payments") { return TagTone.Violet; }
    if eq_ci(t, "design") { return TagTone.Pink; }
    if eq_ci(t, "e-commerce") || eq_ci(t, "ecommerce") { return TagTone.Amber; }
    if eq_ci(t, "security") { return TagTone.Green; }
    TagTone.Gray
}

fn category_at(idx: i64) -> const u8[:] {
    if idx == 0 { return "Productivity"; }
    if idx == 1 { return "Planning"; }
    if idx == 2 { return "Design"; }
    if idx == 3 { return "Payments"; }
    if idx == 4 { return "E-commerce"; }
    if idx == 5 { return "Developer Tools"; }
    "CRM"
}

fn owner_at(idx: i64) -> const u8[:] {
    let m = idx % 4;
    if m == 1 { return "Jonas Weber"; }
    if m == 2 { return "Lea Braun"; }
    if m == 3 { return "Tom Fischer"; }
    "Mara Klein"
}

fn saved_view_at(idx: i64) -> const u8[:] {
    if idx == 1 { return "Enterprise EMEA"; }
    if idx == 2 { return "Founder-led"; }
    if idx == 3 { return "Partner channel"; }
    "Head of Sales"
}

// --- Constructors & Builders for CrmActivityNote & CrmCompany ---

fn note_new(author: const u8[:], summary: const u8[:], timestamp: const u8[:]) -> CrmActivityNote {
    var n = CrmActivityNote { .. };
    set32(n.author, author);
    set128(n.summary, summary);
    set24(n.timestamp, timestamp);
    n
}

fn company_new(
    id: const u8[:],
    name: const u8[:],
    category: const u8[:],
    domain: const u8[:],
    owner: const u8[:],
    value: i64,
    stage: CrmStage,
) -> CrmCompany {
    var c = CrmCompany { value: value, stage: stage, .. };
    set32(c.id, id);
    set48(c.name, name);
    set32(c.category, category);
    set48(c.domain, domain);
    set32(c.owner, owner);
    set32(c.contact, "Taylor Brooks");
    set48(c.contact_email, str("ops@", domain));
    set40(c.contact_role, "VP Operations");
    set24(c.last_contact, "Today");
    set48(c.next_step, "Security review");
    set24(c.renewal_date, "Oct 15");
    c.notes.push(note_new(owner, str("Shared enterprise pricing deck with ", name, " buying group."), "2d ago"));
    c
}

fn with_contact(c: CrmCompany, name: const u8[:], email: const u8[:], role: const u8[:]) -> CrmCompany {
    var out = c;
    set32(out.contact, name);
    set48(out.contact_email, email);
    set40(out.contact_role, role);
    out
}

fn with_last_contact(c: CrmCompany, last_contact: const u8[:]) -> CrmCompany {
    var out = c;
    set24(out.last_contact, last_contact);
    out
}

fn with_next_step(c: CrmCompany, next_step: const u8[:]) -> CrmCompany {
    var out = c;
    set48(out.next_step, next_step);
    out
}

fn with_renewal_date(c: CrmCompany, renewal_date: const u8[:]) -> CrmCompany {
    var out = c;
    set24(out.renewal_date, renewal_date);
    out
}

fn with_notes(c: CrmCompany, notes: const CrmActivityNote[:]) -> CrmCompany {
    var out = c;
    out.notes.clear();
    for i in 0..min(notes.len, 8) {
        out.notes.push(notes[i]);
    }
    out
}

// --- Pure Formatting, Currency, Metrics & Filtering/Sorting Functions ---

fn format_thousands(n: i64) -> u8[>..] {
    let raw = str(n);
    var out: u8[>..] = [];
    let neg = raw.len > 0 && raw[0] == '-';
    let start: i64 = if neg { 1 } else { 0 };
    if neg { out.push('-'); }
    let digits_len = raw.len - start;
    for i in 0..digits_len {
        if i > 0 && ((digits_len - i) % 3) == 0 {
            out.push(',');
        }
        out.push(raw[start + i]);
    }
    out
}

fn parse_currency_u64(raw: const u8[:]) -> i64, bool {
    var val: i64 = 0;
    var digits: i64 = 0;
    for b in raw {
        if b >= '0' && b <= '9' {
            if digits < 15 {
                val = val * 10 + (b - '0');
            }
            digits += 1;
        }
    }
    if digits == 0 { return 0, false; }
    return val, true;
}

fn pipeline_summary(companies: const CrmCompany[:]) -> PipelineMetrics {
    var total_pipeline: i64 = 0;
    var weighted_forecast: i64 = 0;
    var closed_won: i64 = 0;
    var active_count: i64 = 0;
    for c in companies {
        total_pipeline += c.value;
        weighted_forecast += (c.value * probability(c.stage)) / 100;
        if c.stage == CrmStage.Won {
            closed_won += c.value;
        }
        if c.stage != CrmStage.Won && c.stage != CrmStage.Lost {
            active_count += 1;
        }
    }
    PipelineMetrics {
        total_pipeline: total_pipeline,
        weighted_forecast: weighted_forecast,
        closed_won: closed_won,
        active_count: active_count,
    }
}

fn compare_companies_col(a: const CrmCompany&, b: const CrmCompany&, col: i64, dir: SortDir) -> i64 {
    let ord: i64 = if col == 0 {
        cmp_ci(a.name, b.name)
    } else if col == 1 {
        cmp_ci(a.category, b.category)
    } else if col == 2 {
        cmp_ci(a.domain, b.domain)
    } else if col == 3 {
        cmp_ci(a.owner, b.owner)
    } else if col == 4 {
        if a.value < b.value { -1 } else if a.value > b.value { 1 } else { 0 }
    } else if col == 5 {
        let ra = sort_rank(a.stage);
        let rb = sort_rank(b.stage);
        if ra < rb { -1 } else if ra > rb { 1 } else { 0 }
    } else {
        cmp_bytes(a.last_contact, b.last_contact)
    };
    match dir {
        Asc => ord,
        Desc => -ord,
    }
}

fn filter_and_sort_companies(
    companies: const CrmCompany[:],
    stage_flt: CrmStageFilter,
    query: const u8[:],
    has_sort: bool = false,
    sort_col: i64 = 0,
    sort_dir: SortDir = SortDir.Asc,
) -> i64[>..] {
    let q = trim_ws(query);
    var out: i64[>..] = [];
    for idx in 0..companies.len {
        let c = companies[idx];
        let stage_ok = stage_filter_matches(stage_flt, c.stage);
        let query_ok = q.len == 0
            || kui::contains_ci(c.name, q)
            || kui::contains_ci(c.category, q)
            || kui::contains_ci(c.domain, q)
            || kui::contains_ci(c.owner, q)
            || kui::contains_ci(c.contact, q)
            || kui::contains_ci(as_str(c.stage), q);
        if stage_ok && query_ok {
            out.push(idx);
        }
    }
    if has_sort && out.len > 1 {
        // Stable insertion sort preserves relative tie order identically to Rust slice::sort_by.
        for i in 1..out.len {
            let cur = out[i];
            var j = i;
            while j > 0 && compare_companies_col(companies[out[j - 1]], companies[cur], sort_col, sort_dir) > 0 {
                out[j] = out[j - 1];
                j -= 1;
            }
            out[j] = cur;
        }
    }
    out
}

fn default_companies() -> CrmCompany[..32] {
    var list: CrmCompany[..32] = [];
    let notion_notes: CrmActivityNote[2] = [
        note_new("Mara Klein", "Legal reviewed redlines on SSO + audit log addendum; final sign-off Friday.", "Today · 10:15"),
        note_new("Elena Rostova", "Confirmed 320 seats for workspace rollout across product and ops.", "Mar 4"),
    ];
    list.push(
        company_new("notion", "Notion", "Productivity", "notion.so", "Mara Klein", 48000, CrmStage.Negotiation)
            .with_contact("Elena Rostova", "elena@notion.so", "VP Operations")
            .with_last_contact("Today")
            .with_next_step("Redline MSA clause 4")
            .with_renewal_date("Oct 14")
            .with_notes(notion_notes)
    );
    list.push(
        company_new("linear", "Linear", "Planning", "linear.app", "Jonas Weber", 12500, CrmStage.Proposal)
            .with_contact("Lukas Lindqvist", "lukas@linear.app", "Head of Engineering")
            .with_last_contact("Yesterday")
            .with_next_step("Demo triage sync")
            .with_renewal_date("Nov 02")
    );
    list.push(
        company_new("figma", "Figma", "Design", "figma.com", "Mara Klein", 86000, CrmStage.Won)
            .with_contact("Clara Chen", "clara@figma.com", "Design Systems Lead")
            .with_last_contact("Mar 6")
            .with_next_step("Kickoff workshop")
            .with_renewal_date("Mar 06")
    );
    list.push(
        company_new("stripe", "Stripe", "Payments", "stripe.com", "Lea Braun", 124000, CrmStage.Qualified)
            .with_contact("David Park", "david@stripe.com", "Enterprise Partnerships")
            .with_last_contact("Mar 5")
            .with_next_step("Security questionnaire")
            .with_renewal_date("Dec 01")
    );
    list.push(
        company_new("shopify", "Shopify", "E-commerce", "shopify.com", "Jonas Weber", 9800, CrmStage.New)
            .with_contact("Hannah Moreau", "hannah@shopify.com", "Merchant Platform")
            .with_last_contact("Mar 4")
            .with_next_step("Discovery call")
            .with_renewal_date("Jan 18")
    );
    list.push(
        company_new("vercel", "Vercel", "Developer Tools", "vercel.com", "Lea Braun", 62000, CrmStage.Proposal)
            .with_contact("Mateo Silva", "mateo@vercel.com", "VP Infrastructure")
            .with_last_contact("Mar 3")
            .with_next_step("Volume tier review")
            .with_renewal_date("Sep 28")
    );
    list.push(
        company_new("airtable", "Airtable", "Productivity", "airtable.com", "Mara Klein", 37500, CrmStage.Qualified)
            .with_contact("Rachel Kim", "rachel@airtable.com", "Product Ops")
            .with_last_contact("Mar 1")
            .with_next_step("Stakeholder demo")
            .with_renewal_date("Nov 19")
    );
    list.push(
        company_new("hubspot", "HubSpot", "CRM", "hubspot.com", "Tom Fischer", 21000, CrmStage.New)
            .with_contact("Owen Gallagher", "owen@hubspot.com", "RevOps Director")
            .with_last_contact("Feb 27")
            .with_next_step("Intro sequence")
            .with_renewal_date("Feb 10")
    );
    list.push(
        company_new("clickup", "ClickUp", "Planning", "clickup.com", "Tom Fischer", 6400, CrmStage.Lost)
            .with_contact("Sofia Patel", "sofia@clickup.com", "Workspace Admin")
            .with_last_contact("Feb 25")
            .with_next_step("Revisit Q4")
            .with_renewal_date("Aug 30")
    );
    list.push(
        company_new("webflow", "Webflow", "Design", "webflow.com", "Lea Braun", 18900, CrmStage.Negotiation)
            .with_contact("Noah Bennett", "noah@webflow.com", "Brand Studio Lead")
            .with_last_contact("Feb 24")
            .with_next_step("Procurement approval")
            .with_renewal_date("Oct 29")
    );
    list
}

// --- Heap-backed Undo/Redo Pool Operations (32-step exact snapshot fidelity) ---

fn pool_remove_entry(entry_idx: i64) {
    if entry_idx < 0 || entry_idx >= undo_pool.entries.len { return; }
    let ent = undo_pool.entries[entry_idx];
    let st = ent.start;
    let cnt = ent.count;
    if cnt > 0 && st >= 0 && st + cnt <= undo_pool.rows.len {
        let total = undo_pool.rows.len;
        for i in (st + cnt)..total {
            undo_pool.rows[i - cnt] = undo_pool.rows[i];
        }
        undo_pool.rows.resize(total - cnt);
        for i in 0..undo_pool.entries.len {
            if undo_pool.entries[i].start > st {
                undo_pool.entries[i].start -= cnt;
            }
        }
    }
    let elen = undo_pool.entries.len;
    for i in (entry_idx + 1)..elen {
        undo_pool.entries[i - 1] = undo_pool.entries[i];
    }
    undo_pool.entries.resize(elen - 1);
}

fn clear_undo_session(session: i64) {
    if session <= 0 { return; }
    var i = undo_pool.entries.len - 1;
    while i >= 0 {
        if undo_pool.entries[i].session == session {
            pool_remove_entry(i);
        }
        i -= 1;
    }
}

fn sync_undo_counts(s: CrmScreen&) {
    var u_cnt: i64 = 0;
    var r_cnt: i64 = 0;
    if s.undo_session > 0 {
        for ent in undo_pool.entries {
            if ent.session == s.undo_session {
                if ent.is_redo { r_cnt += 1; } else { u_cnt += 1; }
            }
        }
    }
    s.undo_len = u_cnt;
    s.redo_len = r_cnt;
}

fn pool_push_companies(session: i64, is_redo: bool, companies: const CrmCompany[..32]&) {
    let start = undo_pool.rows.len;
    let cnt = companies.len;
    for i in 0..cnt {
        undo_pool.rows.push(companies[i]);
    }
    undo_pool.entries.push(CrmUndoEntry { session: session, is_redo: is_redo, start: start, count: cnt });
}

fn push_undo(s: CrmScreen&) {
    if s.undo_session <= 0 {
        s.undo_session = undo_pool.next_session;
        undo_pool.next_session += 1;
    }
    // Clear redo branch for this session
    var i = undo_pool.entries.len - 1;
    while i >= 0 {
        if undo_pool.entries[i].session == s.undo_session && undo_pool.entries[i].is_redo {
            pool_remove_entry(i);
        }
        i -= 1;
    }
    // Enforce 32-snapshot cap by removing oldest undo entry for this session
    var u_cnt: i64 = 0;
    var oldest: i64 = -1;
    for idx in 0..undo_pool.entries.len {
        if undo_pool.entries[idx].session == s.undo_session && !undo_pool.entries[idx].is_redo {
            if oldest < 0 { oldest = idx; }
            u_cnt += 1;
        }
    }
    if u_cnt >= MAX_UNDO_STEPS && oldest >= 0 {
        pool_remove_entry(oldest);
    }
    pool_push_companies(s.undo_session, false, s.companies);
    sync_undo_counts(s);
}

fn undo(s: CrmScreen&, ui: kui_ui::Ui&) -> bool {
    if s.undo_session <= 0 { return false; }
    var target: i64 = -1;
    var i = undo_pool.entries.len - 1;
    while i >= 0 {
        if undo_pool.entries[i].session == s.undo_session && !undo_pool.entries[i].is_redo {
            target = i;
            break;
        }
        i -= 1;
    }
    if target < 0 { return false; }
    let ent = undo_pool.entries[target];
    var restored: CrmCompany[..32] = [];
    for k in 0..min(ent.count, MAX_COMPANIES) {
        restored.push(undo_pool.rows[ent.start + k]);
    }
    pool_remove_entry(target);
    pool_push_companies(s.undo_session, true, s.companies);
    s.companies = restored;
    s.has_editing_cell = false;
    s.has_picker_cell = false;
    if s.has_active_cell && s.active_row >= s.companies.len { s.has_active_cell = false; }
    sync_undo_counts(s);
    show_toast(s, kui::tr(ui, "Undid last change", "已撤销上次修改"));
    true
}

fn redo(s: CrmScreen&, ui: kui_ui::Ui&) -> bool {
    if s.undo_session <= 0 { return false; }
    var target: i64 = -1;
    var i = undo_pool.entries.len - 1;
    while i >= 0 {
        if undo_pool.entries[i].session == s.undo_session && undo_pool.entries[i].is_redo {
            target = i;
            break;
        }
        i -= 1;
    }
    if target < 0 { return false; }
    let ent = undo_pool.entries[target];
    var restored: CrmCompany[..32] = [];
    for k in 0..min(ent.count, MAX_COMPANIES) {
        restored.push(undo_pool.rows[ent.start + k]);
    }
    pool_remove_entry(target);
    pool_push_companies(s.undo_session, false, s.companies);
    s.companies = restored;
    s.has_editing_cell = false;
    s.has_picker_cell = false;
    if s.has_active_cell && s.active_row >= s.companies.len { s.has_active_cell = false; }
    sync_undo_counts(s);
    show_toast(s, kui::tr(ui, "Redid change", "已重做修改"));
    true
}

// --- CrmScreen Constructors, Builders, Accessors & Mutators ---

fn ensure_editors(s: CrmScreen&, base: u64) {
    let cid = key(base, "cell-ed");
    if s.editors_init && s.cell_ed.id == cid { return; }
    s.editors_init = true;
    s.cell_ed = kui::Editor { id: cid, mode: kui::InputMode.Single, placeholder: "Value", .. };
    s.search_ed = kui::Editor { id: key(base, "search-ed"), mode: kui::InputMode.Search, placeholder: "Filter companies or owners…", .. };
    s.new_name_ed = kui::Editor { id: key(base, "new-name-ed"), mode: kui::InputMode.Single, placeholder: "Company name", .. };
    s.new_domain_ed = kui::Editor { id: key(base, "new-domain-ed"), mode: kui::InputMode.Single, placeholder: "acme.com", .. };
    s.new_value_ed = kui::Editor { id: key(base, "new-value-ed"), mode: kui::InputMode.Single, placeholder: "25,000", .. };
    s.note_ed = kui::Editor { id: key(base, "note-ed"), mode: kui::InputMode.Single, placeholder: "Log a call or note…", .. };
}

fn new(id: const u8[:] = "crm") -> CrmScreen {
    var sh = kui::app_shell_new(id, kui::AppShellLayout.Inset);
    sh.workspace_idx = 0;
    sh.custom_workspace = "";
    sh.active_nav = 1;
    sh.side_cards = true;
    sh.has_work_area = false;
    sh.panel_open = false;
    sh.panel_width = 340.0;

    var s = CrmScreen {
        id_str: id,
        shell: sh,
        standalone: false,
        loading: false,
        empty: false,
        active_view: CrmView.Companies,
        display_mode: CrmDisplayMode.Table,
        stage_filter: CrmStageFilter.All,
        companies: default_companies(),
        composer_stage: CrmStage.Qualified,
        composer_owner_idx: 0,
        measured_width: 900.0,
        boot_at: kui_ui::now_secs(),
        ..
    };
    set48(s.workspace, "Acme");
    set48(s.user_name, "Alex Morgan");
    set64(s.user_email, "alex@acme.ai");
    set48(s.saved_view, "Head of Sales");
    ensure_editors(s, kui_ui::eid_hash(id));
    s
}

fn with_standalone(s: CrmScreen, standalone: bool) -> CrmScreen {
    var out = s;
    out.standalone = standalone;
    out
}

fn with_workspace(s: CrmScreen, workspace: const u8[:]) -> CrmScreen {
    var out = s;
    set48(out.workspace, workspace);
    out.shell = kui::app_shell_with_workspace(out.shell, workspace);
    out
}

fn with_user(s: CrmScreen, name: const u8[:], email: const u8[:]) -> CrmScreen {
    var out = s;
    set48(out.user_name, name);
    set64(out.user_email, email);
    out
}

fn with_loading(s: CrmScreen, loading: bool) -> CrmScreen {
    var out = s;
    out.loading = loading;
    out
}

fn with_empty(s: CrmScreen, empty: bool) -> CrmScreen {
    var out = s;
    out.empty = empty;
    out
}

fn with_view(s: CrmScreen, view: CrmView) -> CrmScreen {
    var out = s;
    out.active_view = view;
    out
}

fn with_display_mode(s: CrmScreen, mode: CrmDisplayMode) -> CrmScreen {
    var out = s;
    out.display_mode = mode;
    out
}

fn with_companies(s: CrmScreen, companies: const CrmCompany[:]) -> CrmScreen {
    var out = s;
    out.companies.clear();
    for i in 0..min(companies.len, MAX_COMPANIES) {
        out.companies.push(companies[i]);
    }
    out
}

fn set_loading(s: CrmScreen&, loading: bool) { s.loading = loading; }
fn set_empty(s: CrmScreen&, empty: bool) { s.empty = empty; }
fn is_loading(s: const CrmScreen&) -> bool { s.loading }
fn is_empty(s: const CrmScreen&) -> bool { s.empty }
fn active_view(s: const CrmScreen&) -> CrmView { s.active_view }
fn display_mode(s: const CrmScreen&) -> CrmDisplayMode { s.display_mode }
fn companies(s: const CrmScreen&) -> const CrmCompany[:] { s.companies }
fn shell(s: CrmScreen&) -> kui::AppShell& { s.shell }

// --- Events & Toast Helpers ---

fn show_toast(s: CrmScreen&, msg: const u8[:]) {
    set96(s.toast_msg, msg);
    s.toast_timer = kui::ProToastTimer { started: kui_ui::now_secs(), paused: 0.0, hover_start: -1.0 };
}

fn emit_event(s: CrmScreen&, ev: CrmEvent) {
    if s.events.len < 8 {
        s.events.push(ev);
    }
}

fn emit_simple(s: CrmScreen&, kind: CrmEventKind, cid: const u8[:] = "", val: const u8[:] = "") {
    var ev = CrmEvent { kind: kind, .. };
    set32(ev.company_id, cid);
    set128(ev.value, val);
    emit_event(s, ev);
}

// --- Selection & Company Lookup Helpers ---

fn find_company_idx(s: const CrmScreen&, cid: const u8[:]) -> i64 {
    for i in 0..s.companies.len {
        if s.companies[i].id == cid { return i; }
    }
    -1
}

fn is_row_selected(s: const CrmScreen&, cid: const u8[:]) -> bool {
    for id in s.selected_rows {
        if id == cid { return true; }
    }
    false
}

fn toggle_row_selected(s: CrmScreen&, cid: const u8[:]) {
    for i in 0..s.selected_rows.len {
        if s.selected_rows[i] == cid {
            let last = s.selected_rows.len - 1;
            for j in i..last {
                s.selected_rows[j] = s.selected_rows[j + 1];
            }
            s.selected_rows.resize(last);
            return;
        }
    }
    if s.selected_rows.len < MAX_COMPANIES {
        s.selected_rows.push(buf32(cid));
    }
}

fn remove_selected_id(s: CrmScreen&, cid: const u8[:]) {
    for i in 0..s.selected_rows.len {
        if s.selected_rows[i] == cid {
            let last = s.selected_rows.len - 1;
            for j in i..last {
                s.selected_rows[j] = s.selected_rows[j + 1];
            }
            s.selected_rows.resize(last);
            return;
        }
    }
}

fn open_inspector(s: CrmScreen&, cid: const u8[:]) {
    s.has_inspector = true;
    set32(s.inspector_id, cid);
    s.shell.panel_open = true;
    emit_simple(s, CrmEventKind.CompanySelected, cid);
}

// --- Spreadsheet Cell Access, Editing & Pickers ---

fn cell_text(s: const CrmScreen&, company_idx: i64, col: i64) -> u8[>..] {
    if company_idx < 0 || company_idx >= s.companies.len { return str(""); }
    let c = s.companies[company_idx];
    if s.active_view == CrmView.Contacts {
        if col == 0 { return str(c.contact); }
        if col == 1 { return str(c.name); }
        if col == 2 { return str(c.contact_email); }
        if col == 3 { return str(c.contact_role); }
        if col == 4 { return str(c.owner); }
        return str(c.last_contact);
    }
    if s.active_view == CrmView.Renewals {
        if col == 0 { return str(c.name); }
        if col == 1 { return format_thousands(c.value); }
        if col == 2 { return str(c.renewal_date); }
        if col == 3 { return str(as_str(c.stage)); }
        if col == 4 { return str(c.owner); }
        return str(c.next_step);
    }
    if col == 0 { return str(c.name); }
    if col == 1 { return str(c.category); }
    if col == 2 { return str(c.domain); }
    if col == 3 { return str(c.owner); }
    if col == 4 { return format_thousands(c.value); }
    if col == 5 { return str(as_str(c.stage)); }
    str(c.last_contact)
}

fn cell_picker_kind(view: CrmView, col: i64) -> CellPickerKind, bool {
    if view == CrmView.Companies || view == CrmView.Deals {
        if col == 1 { return CellPickerKind.Category, true; }
        if col == 3 { return CellPickerKind.Owner, true; }
        if col == 5 { return CellPickerKind.Stage, true; }
        return CellPickerKind.Stage, false;
    }
    if view == CrmView.Contacts {
        if col == 4 { return CellPickerKind.Owner, true; }
        return CellPickerKind.Stage, false;
    }
    if col == 3 { return CellPickerKind.Stage, true; }
    if col == 4 { return CellPickerKind.Owner, true; }
    return CellPickerKind.Stage, false;
}

fn start_cell_interaction(s: CrmScreen&, company_idx: i64, col: i64, ui: kui_ui::Ui&) {
    if company_idx < 0 || company_idx >= s.companies.len { return; }
    s.has_active_cell = true;
    s.active_row = company_idx;
    s.active_col = col;
    let pkind, has_pk = cell_picker_kind(s.active_view, col);
    if has_pk {
        s.has_editing_cell = false;
        s.has_picker_cell = true;
        s.picker_row = company_idx;
        s.picker_col = col;
        s.picker_kind = pkind;
        ui.clear_focus();
        return;
    }
    s.has_picker_cell = false;
    let current = cell_text(s, company_idx, col);
    s.cell_ed.set_text(current);
    s.has_editing_cell = true;
    s.editing_row = company_idx;
    s.editing_col = col;
    s.editing_just_started = true;
    ui.set_focus(s.cell_ed.id, false);
}

fn commit_cell_edit(s: CrmScreen&, ui: kui_ui::Ui&) {
    if !s.has_editing_cell { return; }
    let company_idx = s.editing_row;
    let col = s.editing_col;
    s.has_editing_cell = false;
    if company_idx < 0 || company_idx >= s.companies.len { return; }

    var next_buf: u8[..128] = [];
    set128(next_buf, trim_ws(s.cell_ed.value));
    let prev_val = cell_text(s, company_idx, col);
    if next_buf == prev_val { return; }

    push_undo(s);
    let cid = s.companies[company_idx].id;
    var col_name: const u8[:] = "last_contact";

    if s.active_view == CrmView.Contacts {
        if col == 0 {
            set32(s.companies[company_idx].contact, next_buf);
            col_name = "contact";
        } else if col == 1 {
            if next_buf.len > 0 { set48(s.companies[company_idx].name, next_buf); }
            col_name = "name";
        } else if col == 2 {
            set48(s.companies[company_idx].contact_email, next_buf);
            col_name = "email";
        } else if col == 3 {
            set40(s.companies[company_idx].contact_role, next_buf);
            col_name = "role";
        } else {
            set24(s.companies[company_idx].last_contact, next_buf);
            col_name = "last_contact";
        }
    } else if s.active_view == CrmView.Renewals {
        if col == 0 {
            if next_buf.len > 0 { set48(s.companies[company_idx].name, next_buf); }
            col_name = "name";
        } else if col == 1 {
            let parsed, ok = parse_currency_u64(next_buf);
            if ok { s.companies[company_idx].value = parsed; }
            col_name = "value";
        } else if col == 2 {
            set24(s.companies[company_idx].renewal_date, next_buf);
            col_name = "renewal_date";
        } else {
            set48(s.companies[company_idx].next_step, next_buf);
            col_name = "next_step";
        }
    } else {
        if col == 0 {
            if next_buf.len > 0 { set48(s.companies[company_idx].name, next_buf); }
            col_name = "name";
        } else if col == 2 {
            set48(s.companies[company_idx].domain, next_buf);
            col_name = "domain";
        } else if col == 4 {
            let parsed, ok = parse_currency_u64(next_buf);
            if ok { s.companies[company_idx].value = parsed; }
            col_name = "value";
        } else {
            set24(s.companies[company_idx].last_contact, next_buf);
            col_name = "last_contact";
        }
    }

    var ev = CrmEvent { kind: CrmEventKind.CellEdited, .. };
    set32(ev.company_id, cid);
    set24(ev.column, col_name);
    set128(ev.value, next_buf);
    emit_event(s, ev);
    let _ = ui;
}

// --- Row Addition, Composer Submission, Notes & Bulk Delete ---

fn add_quick_row(s: CrmScreen&, ui: kui_ui::Ui&) {
    if s.companies.len >= MAX_COMPANIES { return; }
    push_undo(s);
    s.empty = false;
    let n = s.companies.len + 1;
    let cid = str("company-", n);
    let cname = str("New Company ", n);
    let cdom = str("company", n, ".com");
    let row = company_new(cid, cname, "Productivity", cdom, "Mara Klein", 15000, CrmStage.New)
        .with_last_contact("Just now");
    s.companies.push(row);
    let new_idx = s.companies.len - 1;
    emit_simple(s, CrmEventKind.RowAdded, cid);
    show_toast(s, kui::tr(ui, "Added new row", "已添加新行"));
    start_cell_interaction(s, new_idx, 0, ui);
}

fn submit_composer(s: CrmScreen&, ui: kui_ui::Ui&) {
    var name_buf: u8[..48] = [];
    set48(name_buf, trim_ws(s.new_name_ed.value));
    if name_buf.len == 0 || s.companies.len >= MAX_COMPANIES { return; }

    var dom_buf: u8[..48] = [];
    set48(dom_buf, trim_ws(s.new_domain_ed.value));
    var val_buf: u8[..32] = [];
    set32(val_buf, trim_ws(s.new_value_ed.value));

    var slug: u8[..24] = [];
    for b in name_buf {
        let is_alnum = (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9');
        if is_alnum && slug.len < 24 {
            slug.push(ascii_lower(b));
        }
    }
    let slug_str: const u8[:] = if slug.len > 0 { slug } else { "account" };
    if dom_buf.len == 0 {
        set48(dom_buf, str(slug_str, ".com"));
    }
    let parsed_v, ok_v = parse_currency_u64(val_buf);
    let val: i64 = if ok_v { parsed_v } else { 24000 };
    let owner = owner_at(s.composer_owner_idx);
    let id_prefix: const u8[:] = if slug.len > 0 { slug } else { "deal" };
    let cid = str(id_prefix, "-", s.companies.len + 1);

    push_undo(s);
    s.empty = false;
    let new_comp = company_new(cid, name_buf, "Productivity", dom_buf, owner, val, s.composer_stage)
        .with_last_contact("Just now");
    // Insert at index 0 (matches crm.rs:1454)
    s.companies.push(new_comp);
    var idx = s.companies.len - 1;
    while idx > 0 {
        s.companies[idx] = s.companies[idx - 1];
        idx -= 1;
    }
    s.companies[0] = new_comp;

    s.new_name_ed.set_text("");
    s.new_domain_ed.set_text("");
    s.new_value_ed.set_text("");
    s.composer_open = false;
    ui.clear_focus();
    emit_simple(s, CrmEventKind.RowAdded, cid);
    show_toast(s, str(kui::tr(ui, "Added ", "已添加 "), name_buf));
}

fn submit_note(s: CrmScreen&, ui: kui_ui::Ui&) {
    if !s.has_inspector { return; }
    var note_buf: u8[..128] = [];
    set128(note_buf, trim_ws(s.note_ed.value));
    if note_buf.len == 0 { return; }

    let cidx = find_company_idx(s, s.inspector_id);
    if cidx < 0 { return; }

    let author: const u8[:] = if s.user_name.len > 0 { s.user_name } else { "Alex Morgan" };
    let new_note = note_new(author, note_buf, "Just now");
    // Prepend at index 0 (preserve up to 8 per-company notes)
    if s.companies[cidx].notes.len < 8 {
        s.companies[cidx].notes.push(new_note);
    }
    var ni = s.companies[cidx].notes.len - 1;
    while ni > 0 {
        s.companies[cidx].notes[ni] = s.companies[cidx].notes[ni - 1];
        ni -= 1;
    }
    s.companies[cidx].notes[0] = new_note;
    set24(s.companies[cidx].last_contact, "Just now");
    s.note_ed.set_text("");
    emit_simple(s, CrmEventKind.NoteAdded, s.inspector_id, note_buf);
    show_toast(s, kui::tr(ui, "Activity note logged", "已记录跟进备注"));
}

fn delete_selected_rows(s: CrmScreen&, ui: kui_ui::Ui&) {
    if s.selected_rows.len == 0 { return; }
    push_undo(s);
    var ev = CrmEvent { kind: CrmEventKind.RowsDeleted, deleted_count: s.selected_rows.len, .. };
    for i in 0..min(s.selected_rows.len, 12) {
        ev.deleted_ids.push(s.selected_rows[i]);
    }
    var kept: CrmCompany[..32] = [];
    for c in s.companies {
        if !is_row_selected(s, c.id) {
            kept.push(c);
        }
    }
    if s.has_inspector && is_row_selected(s, s.inspector_id) {
        s.has_inspector = false;
        s.inspector_id.clear();
        s.shell.panel_open = false;
    }
    let del_n = s.selected_rows.len;
    s.companies = kept;
    s.selected_rows.clear();
    s.has_active_cell = false;
    s.has_editing_cell = false;
    s.has_picker_cell = false;
    emit_event(s, ev);
    show_toast(s, str(kui::tr(ui, "Deleted ", "已删除 "), del_n, " ", kui::tr(ui, "rows", "行")));
}

// --- Visual Primitives ---

fn render_dtc_tag(ui: kui_ui::Ui&, text_lbl: const u8[:], tone: TagTone, p: kui::ProPalette) -> kui_ui::El {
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
        .child(kui_ui::text_el(ui, text_lbl).text_size(12.0).font_medium().text_color(fg).whitespace_nowrap())
}

fn render_company_logo(ui: kui_ui::Ui&, cid: const u8[:], name: const u8[:], side: f32, p: kui::ProPalette) -> kui_ui::El {
    let gs = max(10.0, round(side * 0.66));
    let mono = if p.dark { p.ink } else { kui_ui::rgb(0x171717) };
    let k = trim_ws(cid);
    var has_mark = true;
    var mark = kui_ui::div(ui);
    if eq_ci(k, "notion") { mark = kui::pro_svg(ui, MARK_NOTION, gs, 24.0, mono); }
    else if eq_ci(k, "linear") { mark = kui::pro_svg(ui, MARK_LINEAR, gs, 24.0, kui_ui::rgb(0x5e6ad2)); }
    else if eq_ci(k, "figma") { mark = kui::pro_svg(ui, MARK_FIGMA, gs, 24.0, kui_ui::rgb(0xf24e1e)); }
    else if eq_ci(k, "stripe") { mark = kui::pro_svg(ui, MARK_STRIPE, gs, 24.0, kui_ui::rgb(0x635bff)); }
    else if eq_ci(k, "shopify") { mark = kui::pro_svg(ui, MARK_SHOPIFY, gs, 24.0, kui_ui::rgb(0x5fc88a)); }
    else if eq_ci(k, "vercel") { mark = kui::pro_svg(ui, MARK_VERCEL, gs, 24.0, mono); }
    else if eq_ci(k, "airtable") { mark = kui::pro_svg(ui, MARK_AIRTABLE, gs, 24.0, kui_ui::rgb(0x18bfff)); }
    else if eq_ci(k, "hubspot") { mark = kui::pro_svg(ui, MARK_HUBSPOT, gs, 24.0, kui_ui::rgb(0xff7a59)); }
    else if eq_ci(k, "clickup") { mark = kui::pro_svg(ui, MARK_CLICKUP, gs, 24.0, kui_ui::rgb(0xa651f0)); }
    else if eq_ci(k, "webflow") { mark = kui::pro_svg(ui, MARK_WEBFLOW, gs, 24.0, kui_ui::rgb(0x0190fe)); }
    else {
        let art = kui::pro_app_artwork(name);
        if art.len > 0 {
            mark = kui_ui::svg_el(ui, art, gs, 24.0, mono);
        } else {
            has_mark = false;
        }
    }
    if !has_mark {
        let tn = trim_ws(name);
        var init_b: u8[..4] = [];
        if tn.len > 0 {
            let b0 = tn[0];
            if b0 < 0x80 {
                init_b.push(if b0 >= 'a' && b0 <= 'z' { b0 - 32 } else { b0 });
            } else {
                let _, nxt = kui_ui::utf8_next(tn, 0);
                for bi in 0..min(nxt, 4) { init_b.push(tn[bi]); }
            }
        } else {
            init_b.push('C');
        }
        mark = kui_ui::text_el(ui, init_b)
            .text_size(10.5)
            .font_semibold()
            .text_color(if p.dark { p.muted } else { kui_ui::rgb(0x525252) });
    }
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
    if v == CrmView.Renewals && p.dark {
        tile = tile.border_1().border_color(p.line_strong);
    }
    tile
}

fn render_checkbox(ui: kui_ui::Ui&, eid: u64, aria: const u8[:], checked: bool, mixed: bool, p: kui::ProPalette) -> kui_ui::El {
    let active = checked || mixed;
    let bg = if active { p.primary } else { p.card };
    let ring = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.26) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.22) };
    var box = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.CheckBox)
        .aria_label(aria)
        .checked(checked)
        .tab_index(0)
        .size(14.0)
        .rounded(4.0)
        .bg(bg)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(p.focus);
    if !active {
        box = box.border_1().border_color(ring);
    } else {
        box = box.child(kui::pro_icon(ui, if mixed && !checked { kui::ProIcon.Minus } else { kui::ProIcon.Check }, 10.0, p.on_primary));
    }
    box
}

// --- Column Specs ---

struct ColSpec {
    label: const u8[:],
    weight: f32,
    use_svg: bool,
    svg: const u8[:],
    icon: kui::ProIcon,
}

fn col_count_for_view(view: CrmView) -> i64 {
    if view == CrmView.Contacts || view == CrmView.Renewals { return 6; }
    7
}

fn col_spec(view: CrmView, col: i64, ui: const kui_ui::Ui&) -> ColSpec {
    if view == CrmView.Contacts {
        if col == 0 { return ColSpec { label: kui::tr(ui, "Contact", "联系人"), weight: 0.20, use_svg: false, svg: "", icon: kui::ProIcon.User }; }
        if col == 1 { return ColSpec { label: kui::tr(ui, "Company", "公司"), weight: 0.18, use_svg: true, svg: ICON_COL_TEXT, icon: kui::ProIcon.Building }; }
        if col == 2 { return ColSpec { label: kui::tr(ui, "Email", "邮箱"), weight: 0.22, use_svg: false, svg: "", icon: kui::ProIcon.Mail }; }
        if col == 3 { return ColSpec { label: kui::tr(ui, "Role", "职位"), weight: 0.16, use_svg: true, svg: ICON_COL_TAG, icon: kui::ProIcon.Users }; }
        if col == 4 { return ColSpec { label: kui::tr(ui, "Owner", "负责人"), weight: 0.13, use_svg: false, svg: "", icon: kui::ProIcon.Users }; }
        return ColSpec { label: kui::tr(ui, "Last contact", "最近联系"), weight: 0.11, use_svg: false, svg: "", icon: kui::ProIcon.Calendar };
    }
    if view == CrmView.Renewals {
        if col == 0 { return ColSpec { label: kui::tr(ui, "Company", "公司"), weight: 0.21, use_svg: true, svg: ICON_COL_TEXT, icon: kui::ProIcon.Building }; }
        if col == 1 { return ColSpec { label: kui::tr(ui, "ARR", "年度合同额"), weight: 0.14, use_svg: false, svg: "", icon: kui::ProIcon.Coins }; }
        if col == 2 { return ColSpec { label: kui::tr(ui, "Renewal date", "续约日期"), weight: 0.15, use_svg: false, svg: "", icon: kui::ProIcon.Calendar }; }
        if col == 3 { return ColSpec { label: kui::tr(ui, "Stage", "阶段"), weight: 0.16, use_svg: true, svg: ICON_COL_STAGE, icon: kui::ProIcon.Activity }; }
        if col == 4 { return ColSpec { label: kui::tr(ui, "Owner", "负责人"), weight: 0.16, use_svg: false, svg: "", icon: kui::ProIcon.User }; }
        return ColSpec { label: kui::tr(ui, "Next step", "下一步"), weight: 0.18, use_svg: false, svg: "", icon: kui::ProIcon.Activity };
    }
    if col == 0 { return ColSpec { label: kui::tr(ui, "Company", "公司"), weight: 0.18, use_svg: true, svg: ICON_COL_TEXT, icon: kui::ProIcon.Building }; }
    if col == 1 { return ColSpec { label: kui::tr(ui, "Category", "行业分类"), weight: 0.16, use_svg: true, svg: ICON_COL_TAG, icon: kui::ProIcon.Grid }; }
    if col == 2 { return ColSpec { label: kui::tr(ui, "Domain", "域名"), weight: 0.15, use_svg: false, svg: "", icon: kui::ProIcon.Link }; }
    if col == 3 { return ColSpec { label: kui::tr(ui, "Owner", "负责人"), weight: 0.15, use_svg: false, svg: "", icon: kui::ProIcon.User }; }
    if col == 4 { return ColSpec { label: kui::tr(ui, "Value", "金额"), weight: 0.11, use_svg: false, svg: "", icon: kui::ProIcon.Coins }; }
    if col == 5 { return ColSpec { label: kui::tr(ui, "Stage", "阶段"), weight: 0.13, use_svg: true, svg: ICON_COL_STAGE, icon: kui::ProIcon.Activity }; }
    ColSpec { label: kui::tr(ui, "Last contact", "最近联系"), weight: 0.12, use_svg: false, svg: "", icon: kui::ProIcon.Calendar }
}

// --- Input & Event Processing (`update`) ---

fn is_any_crm_editor_focused(s: const CrmScreen&, ui: const kui_ui::Ui&) -> bool {
    ui.is_focused(s.cell_ed.id)
        || ui.is_focused(s.search_ed.id)
        || ui.is_focused(s.new_name_ed.id)
        || ui.is_focused(s.new_domain_ed.id)
        || ui.is_focused(s.new_value_ed.id)
        || ui.is_focused(s.note_ed.id)
}

fn update_crm(s: CrmScreen&, ui: kui_ui::Ui&, base: u64) {
    s.events.clear();
    ensure_editors(s, base);

    let was_ed_focused = is_any_crm_editor_focused(s, ui);
    var return_consumed = false;
    var esc_consumed = false;

    // 1. Handle Cmd/Ctrl+Z & Cmd/Ctrl+Shift+Z globally (unless shell command palette is open)
    if !s.shell.cmd_open {
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.KeyDown && (ev.meta || ev.ctrl) {
                let k = ui.event_key_name(ev);
                if k == "z" || k == "Z" {
                    if ev.shift { let _ = redo(s, ui); }
                    else { let _ = undo(s, ui); }
                    return;
                }
            }
        }
    }

    // 2. Process persistent Editors
    if s.has_editing_cell {
        if ui.is_focused(s.cell_ed.id) {
            let cev = kui::edit_input(s.cell_ed, ui);
            if cev == kui::EditEvent.Submitted {
                commit_cell_edit(s, ui);
                ui.clear_focus();
                return_consumed = true;
            } else if cev == kui::EditEvent.Cancelled {
                s.has_editing_cell = false;
                ui.clear_focus();
                esc_consumed = true;
            }
        } else if !s.editing_just_started {
            commit_cell_edit(s, ui);
        }
    }
    s.editing_just_started = false;

    if ui.is_focused(s.search_ed.id) {
        let sev = kui::edit_input(s.search_ed, ui);
        if sev == kui::EditEvent.Cancelled {
            ui.clear_focus();
            esc_consumed = true;
        } else if sev == kui::EditEvent.Submitted {
            return_consumed = true;
        }
    }

    if s.composer_open {
        let e1 = kui::edit_input(s.new_name_ed, ui);
        let e2 = kui::edit_input(s.new_domain_ed, ui);
        let e3 = kui::edit_input(s.new_value_ed, ui);
        if e1 == kui::EditEvent.Submitted || e2 == kui::EditEvent.Submitted || e3 == kui::EditEvent.Submitted {
            submit_composer(s, ui);
            return_consumed = true;
        } else if e1 == kui::EditEvent.Cancelled || e2 == kui::EditEvent.Cancelled || e3 == kui::EditEvent.Cancelled {
            s.composer_open = false;
            ui.clear_focus();
            esc_consumed = true;
        }
    }

    if s.has_inspector && ui.is_focused(s.note_ed.id) {
        let nev = kui::edit_input(s.note_ed, ui);
        if nev == kui::EditEvent.Submitted {
            submit_note(s, ui);
            return_consumed = true;
        } else if nev == kui::EditEvent.Cancelled {
            ui.clear_focus();
            esc_consumed = true;
        }
    }

    // 3. Click-outside scrims & header popovers
    if ui.was_clicked(key(base, "saved-view-scrim")) {
        s.saved_view_menu_open = false;
    }
    if ui.was_clicked(key(base, "all-views-scrim")) {
        s.all_views_menu_open = false;
    }

    if ui.was_clicked(key(base, "saved-view-btn")) {
        s.saved_view_menu_open = !s.saved_view_menu_open;
        s.all_views_menu_open = false;
    }
    for si in 0..4 {
        let sv_name = saved_view_at(si);
        if ui.was_clicked(kui_ui::eid_child(key(base, "sv"), sv_name)) {
            set48(s.saved_view, sv_name);
            s.saved_view_menu_open = false;
        }
    }

    if ui.was_clicked(key(base, "fav-star")) {
        s.starred = !s.starred;
        var ev = CrmEvent { kind: CrmEventKind.FavoriteToggled, flag: s.starred, .. };
        emit_event(s, ev);
        show_toast(s, if s.starred { kui::tr(ui, "Added to favorites", "已添加到收藏") } else { kui::tr(ui, "Removed from favorites", "已取消收藏") });
    }
    if ui.was_clicked(key(base, "undo-btn")) {
        let _ = undo(s, ui);
    }
    if ui.was_clicked(key(base, "redo-btn")) {
        let _ = redo(s, ui);
    }

    // 4. Tabs bar & All-views popover actions
    if ui.was_clicked(key(base, "new-view-btn")) {
        s.composer_open = !s.composer_open;
        if s.composer_open { ui.set_focus(s.new_name_ed.id, false); }
    }
    if ui.was_clicked(key(base, "all-views-btn")) {
        s.all_views_menu_open = !s.all_views_menu_open;
        s.saved_view_menu_open = false;
    }
    if ui.was_clicked(key(base, "av-toggle-toolbar")) {
        s.toolbar_open = !s.toolbar_open;
        s.all_views_menu_open = false;
    }
    if ui.was_clicked(key(base, "av-mode-table")) {
        s.display_mode = CrmDisplayMode.Table;
        s.all_views_menu_open = false;
        emit_event(s, CrmEvent { kind: CrmEventKind.DisplayModeChanged, display_mode: CrmDisplayMode.Table, .. });
    }
    if ui.was_clicked(key(base, "av-mode-board")) {
        s.display_mode = CrmDisplayMode.Board;
        s.all_views_menu_open = false;
        emit_event(s, CrmEvent { kind: CrmEventKind.DisplayModeChanged, display_mode: CrmDisplayMode.Board, .. });
    }

    let views = view_all();
    for vi in 0..4 {
        let v = views[vi];
        if ui.was_clicked(kui_ui::eid_child(key(base, "tab"), as_id(v))) {
            s.active_view = v;
            s.has_editing_cell = false;
            s.has_picker_cell = false;
            s.has_active_cell = false;
            emit_event(s, CrmEvent { kind: CrmEventKind.ViewChanged, view: v, .. });
        }
    }

    // 5. Toolbar actions (stage filters, clear search, mode switch, add company)
    if ui.was_clicked(key(base, "flt-all")) {
        s.stage_filter = CrmStageFilter.All;
    }
    let flt_stages: CrmStage[6] = [
        CrmStage.Qualified, CrmStage.Proposal, CrmStage.Negotiation,
        CrmStage.Won, CrmStage.New, CrmStage.Lost,
    ];
    for fi in 0..6 {
        let st = flt_stages[fi];
        if ui.was_clicked(kui_ui::eid_child(key(base, "flt"), as_str(st))) {
            s.stage_filter = stage_filter(st);
        }
    }
    if ui.was_clicked(key(base, "clear-search")) {
        s.search_ed.set_text("");
    }
    if ui.was_clicked(key(base, "mode-table")) {
        s.display_mode = CrmDisplayMode.Table;
        emit_event(s, CrmEvent { kind: CrmEventKind.DisplayModeChanged, display_mode: CrmDisplayMode.Table, .. });
    }
    if ui.was_clicked(key(base, "mode-board")) {
        s.display_mode = CrmDisplayMode.Board;
        emit_event(s, CrmEvent { kind: CrmEventKind.DisplayModeChanged, display_mode: CrmDisplayMode.Board, .. });
    }
    if ui.was_clicked(key(base, "open-composer")) {
        s.composer_open = !s.composer_open;
        if s.composer_open { ui.set_focus(s.new_name_ed.id, false); }
    }

    // 6. Composer actions
    if ui.was_clicked(key(base, "cmp-stage")) {
        let all_st = stage_all();
        let next_pos = (sort_rank(s.composer_stage) + 1) % 6;
        s.composer_stage = all_st[next_pos];
    }
    if ui.was_clicked(key(base, "cmp-owner")) {
        s.composer_owner_idx = (s.composer_owner_idx + 1) % 4;
    }
    if ui.was_clicked(key(base, "cmp-cancel")) {
        s.composer_open = false;
        ui.clear_focus();
    }
    if ui.was_clicked(key(base, "cmp-save")) {
        submit_composer(s, ui);
    }

    // 7. Empty-state & filter-reset actions
    if ui.was_clicked(key(base, "empty-add")) {
        emit_simple(s, CrmEventKind.AddRequested, "", as_id(s.active_view));
        add_quick_row(s, ui);
    }
    if ui.was_clicked(key(base, "reset-filters")) {
        s.stage_filter = CrmStageFilter.All;
        s.search_ed.set_text("");
    }

    // 8. Table header (select-all & column sorting)
    let visible = filter_and_sort_companies(s.companies, s.stage_filter, s.search_ed.value, s.has_sort, s.sort_col, s.sort_dir);

    if ui.was_clicked(key(base, "chk-all")) {
        var all_checked = visible.len > 0;
        for vi in 0..visible.len {
            if !is_row_selected(s, s.companies[visible[vi]].id) {
                all_checked = false;
                break;
            }
        }
        if all_checked {
            for vi in 0..visible.len {
                remove_selected_id(s, s.companies[visible[vi]].id);
            }
        } else {
            for vi in 0..visible.len {
                let cid = s.companies[visible[vi]].id;
                if !is_row_selected(s, cid) && s.selected_rows.len < MAX_COMPANIES {
                    s.selected_rows.push(cid);
                }
            }
        }
    }

    let ncols = col_count_for_view(s.active_view);
    for ci in 0..ncols {
        if ui.was_clicked(kui_ui::eid_index(key(base, "th"), ci)) {
            if s.has_sort && s.sort_col == ci {
                if s.sort_dir == SortDir.Asc {
                    s.sort_dir = SortDir.Desc;
                } else {
                    s.has_sort = false;
                }
            } else {
                s.has_sort = true;
                s.sort_col = ci;
                s.sort_dir = SortDir.Asc;
            }
        }
    }

    // 9. Picker bar actions (checked before cell clicks)
    if s.has_picker_cell && s.picker_row >= 0 && s.picker_row < s.companies.len {
        let prow = s.picker_row;
        let pcid = s.companies[prow].id;
        if ui.was_clicked(key(base, "close-picker")) {
            s.has_picker_cell = false;
        } else if s.picker_kind == CellPickerKind.Stage {
            let all_st = stage_all();
            for si in 0..6 {
                let st = all_st[si];
                if ui.was_clicked(kui_ui::eid_child(key(base, "pick-st"), as_str(st))) {
                    push_undo(s);
                    s.companies[prow].stage = st;
                    s.has_picker_cell = false;
                    var ev = CrmEvent { kind: CrmEventKind.StageChanged, stage: st, .. };
                    set32(ev.company_id, pcid);
                    emit_event(s, ev);
                    break;
                }
            }
        } else if s.picker_kind == CellPickerKind.Category {
            for ci in 0..7 {
                let cat = category_at(ci);
                if ui.was_clicked(kui_ui::eid_child(key(base, "pick-cat"), cat)) {
                    push_undo(s);
                    set32(s.companies[prow].category, cat);
                    s.has_picker_cell = false;
                    var ev = CrmEvent { kind: CrmEventKind.CellEdited, .. };
                    set32(ev.company_id, pcid);
                    set24(ev.column, "category");
                    set128(ev.value, cat);
                    emit_event(s, ev);
                    break;
                }
            }
        } else if s.picker_kind == CellPickerKind.Owner {
            for oi in 0..4 {
                let own = owner_at(oi);
                if ui.was_clicked(kui_ui::eid_child(key(base, "pick-own"), own)) {
                    push_undo(s);
                    set32(s.companies[prow].owner, own);
                    s.has_picker_cell = false;
                    var ev = CrmEvent { kind: CrmEventKind.CellEdited, .. };
                    set32(ev.company_id, pcid);
                    set24(ev.column, "owner");
                    set128(ev.value, own);
                    emit_event(s, ev);
                    break;
                }
            }
        }
    }

    // 10. Table rows, cells, footer & board cards
    let is_key_click = ui.key_press_eid != 0 && ui.key_press_eid == ui.clicked_eid;
    for vi in 0..visible.len {
        let cidx = visible[vi];
        let cid = s.companies[cidx].id;

        if ui.was_clicked(kui_ui::eid_child(key(base, "chk"), cid)) {
            toggle_row_selected(s, cid);
        }
        if ui.was_clicked(kui_ui::eid_child(key(base, "insp"), cid)) {
            open_inspector(s, cid);
        }
        if ui.was_clicked(kui_ui::eid_child(key(base, "bd-card"), cid)) {
            open_inspector(s, cid);
        }

        let cell_row_base = kui_ui::eid_child(key(base, "cell"), cid);
        for col in 0..ncols {
            let cell_eid = kui_ui::eid_index(cell_row_base, col);
            let dbl = ui.double_clicked_eid == cell_eid;
            let sgl = !dbl && !is_key_click && ui.was_clicked(cell_eid);
            if dbl || sgl {
                let already_editing_this = s.has_editing_cell && s.editing_row == cidx && s.editing_col == col;
                if !already_editing_this {
                    if s.has_editing_cell {
                        commit_cell_edit(s, ui);
                    }
                    if dbl {
                        start_cell_interaction(s, cidx, col, ui);
                    } else {
                        s.has_active_cell = true;
                        s.active_row = cidx;
                        s.active_col = col;
                        s.has_picker_cell = false;
                        ui.clear_focus();
                    }
                }
            }
        }
    }

    if ui.was_clicked(key(base, "bulk-clear")) {
        s.selected_rows.clear();
    }
    if ui.was_clicked(key(base, "bulk-delete")) {
        delete_selected_rows(s, ui);
    }
    if ui.was_clicked(key(base, "add-row")) {
        add_quick_row(s, ui);
    }

    // 11. Inspector actions (stage selector & log note button)
    if s.has_inspector {
        let all_st = stage_all();
        for si in 0..6 {
            let st = all_st[si];
            if ui.was_clicked(kui_ui::eid_child(key(base, "insp-st"), as_str(st))) {
                let cidx = find_company_idx(s, s.inspector_id);
                if cidx >= 0 && s.companies[cidx].stage != st {
                    push_undo(s);
                    s.companies[cidx].stage = st;
                    var ev = CrmEvent { kind: CrmEventKind.StageChanged, stage: st, .. };
                    set32(ev.company_id, s.inspector_id);
                    emit_event(s, ev);
                }
            }
        }
        if ui.was_clicked(key(base, "log-note-btn")) {
            submit_note(s, ui);
        }
    }

    // 12. Global keyboard shortcuts (matching crm.rs:1520-1612)
    if s.shell.cmd_open || s.has_editing_cell || was_ed_focused || is_any_crm_editor_focused(s, ui) {
        return;
    }

    for ev in ui.events {
        if ev.kind != kui_ui::UiEventKind.KeyDown { continue; }
        let k = ui.event_key_name(ev);
        if k == "Escape" && !esc_consumed {
            s.has_picker_cell = false;
            s.saved_view_menu_open = false;
            s.all_views_menu_open = false;
            s.composer_open = false;
            return;
        }
        if k == "/" && !ev.ctrl && !ev.meta && !ev.alt {
            s.toolbar_open = true;
            ui.set_focus(s.search_ed.id, false);
            return;
        }
        if ev.ctrl || ev.meta || ev.alt { continue; }

        let vis_now = filter_and_sort_companies(s.companies, s.stage_filter, s.search_ed.value, s.has_sort, s.sort_col, s.sort_dir);
        if vis_now.len == 0 { return; }

        let col_cnt = col_count_for_view(s.active_view);
        if k == "Down" || k == "j" {
            let cur_idx = if s.has_active_cell { s.active_row } else { vis_now[0] };
            let cur_col = if s.has_active_cell { s.active_col } else { 0 };
            var pos: i64 = 0;
            for vi in 0..vis_now.len { if vis_now[vi] == cur_idx { pos = vi; break; } }
            let next_pos = min(pos + 1, vis_now.len - 1);
            s.has_active_cell = true;
            s.active_row = vis_now[next_pos];
            s.active_col = min(cur_col, col_cnt - 1);
        } else if k == "Up" || k == "k" {
            let cur_idx = if s.has_active_cell { s.active_row } else { vis_now[0] };
            let cur_col = if s.has_active_cell { s.active_col } else { 0 };
            var pos: i64 = 0;
            for vi in 0..vis_now.len { if vis_now[vi] == cur_idx { pos = vi; break; } }
            let next_pos = max(0, pos - 1);
            s.has_active_cell = true;
            s.active_row = vis_now[next_pos];
            s.active_col = min(cur_col, col_cnt - 1);
        } else if k == "Right" {
            let cur_idx = if s.has_active_cell { s.active_row } else { vis_now[0] };
            let cur_col = if s.has_active_cell { s.active_col } else { 0 };
            s.has_active_cell = true;
            s.active_row = cur_idx;
            s.active_col = min(cur_col + 1, col_cnt - 1);
        } else if k == "Left" {
            let cur_idx = if s.has_active_cell { s.active_row } else { vis_now[0] };
            let cur_col = if s.has_active_cell { s.active_col } else { 0 };
            s.has_active_cell = true;
            s.active_row = cur_idx;
            s.active_col = max(0, cur_col - 1);
        } else if (k == "Return" || k == "Enter") && !return_consumed {
            if s.has_active_cell && ui.key_press_eid == 0 {
                start_cell_interaction(s, s.active_row, s.active_col, ui);
            }
        } else if k == "i" || k == "I" {
            let tidx = if s.has_active_cell { s.active_row } else { vis_now[0] };
            if tidx >= 0 && tidx < s.companies.len {
                let cid = s.companies[tidx].id;
                if s.has_inspector && s.inspector_id == cid {
                    s.has_inspector = false;
                    s.inspector_id.clear();
                    s.shell.panel_open = false;
                } else {
                    open_inspector(s, cid);
                }
            }
        }
    }
}

// --- Modular UI Section Builders (Compiler-Safe, Outside Loops) ---

fn render_kpi_card(
    ui: kui_ui::Ui&,
    title: const u8[:],
    value_str: const u8[:],
    badge_lbl: const u8[:],
    tone: kui::ProTone,
    compact: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_1()
        .min_w(if compact { 132.0 } else { 150.0 })
        .p(10.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, title).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                .child(kui::pro_badge(ui, badge_lbl, tone, false))
        )
        .child(kui_ui::text_el(ui, value_str).text_size(16.0).font_semibold().text_color(p.strong).whitespace_nowrap())
}

fn render_stage_pill(
    ui: kui_ui::Ui&,
    eid: u64,
    lbl: const u8[:],
    cnt: i64,
    active: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var pill = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Tab)
        .aria_label(lbl)
        .selected(active)
        .tab_index(0)
        .relative()
        .h(26.0)
        .px_pad(9.0)
        .rounded(6.0)
        .bg(if active && !pill_ready { p.select } else { kgpui::transparent_black() })
        .border_1()
        .border_color(if active { if pill_ready { kgpui::transparent_black() } else { p.line_strong } } else { p.line })
        .flex_row()
        .items_center()
        .gap(5.0)
        .cursor_pointer()
        .focus_ring(p.focus);
    if !active { pill = pill.hover_bg(p.hover); }
    var lbl_el = kui_ui::text_el(ui, lbl).text_size(12.0).text_color(if active { p.ink } else { p.text }).whitespace_nowrap();
    if active { lbl_el = lbl_el.font_medium(); }
    pill.child(lbl_el).child(kui_ui::text_el(ui, str(cnt)).text_size(11.0).text_color(p.faint).whitespace_nowrap())
}

fn render_kpi_and_toolbar(s: const CrmScreen&, ui: kui_ui::Ui&, base: u64, compact: bool, p: kui::ProPalette) -> kui_ui::El {
    let metrics = pipeline_summary(s.companies);
    let show_deals_kpi = s.active_view == CrmView.Deals;
    let kpi_amt = kui::pro_phase(ui, key(base, "deals-kpi-phase"), show_deals_kpi, 0.24, 0.18);

    // Stage filter strip with sliding pro_pill_indicator
    let flt_surface = key(base, "stage-flt-strip");
    let flt_sel_eid = match s.stage_filter {
        All => key(base, "flt-all"),
        Stage st => kui_ui::eid_child(key(base, "flt"), as_str(st.stage)),
    };
    let flt_ready = ui.bounds_of(flt_surface).size.width >= 1.0 && ui.bounds_of(flt_sel_eid).size.height >= 1.0;

    var stage_pills = kui_ui::div(ui)
        .id_u64(flt_surface)
        .relative()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(4.0)
        .child(kui::pro_pill_indicator(ui, flt_surface, flt_sel_eid, 6.0, p.select, p.line_strong, false))
        .child(render_stage_pill(ui, key(base, "flt-all"), kui::tr(ui, "All", "全部"), s.companies.len, stage_filter_is_all(s.stage_filter), flt_ready, p));

    let flt_order: CrmStage[6] = [
        CrmStage.Qualified, CrmStage.Proposal, CrmStage.Negotiation,
        CrmStage.Won, CrmStage.New, CrmStage.Lost,
    ];
    for fi in 0..6 {
        let st = flt_order[fi];
        var cnt: i64 = 0;
        for c in s.companies { if c.stage == st { cnt += 1; } }
        let on = stage_filter_eq_stage(s.stage_filter, st);
        stage_pills = stage_pills.child(render_stage_pill(ui, kui_ui::eid_child(key(base, "flt"), as_str(st)), label(st, ui), cnt, on, flt_ready, p));
    }

    // Search input with persistent search_ed + conditional clear x
    let search_focused = ui.is_focused(s.search_ed.id);
    var search_box = kui_ui::div(ui)
        .h(28.0)
        .w(if compact { 150.0 } else { 188.0 })
        .px_pad(8.0)
        .rounded(7.0)
        .bg(p.card)
        .border_1()
        .border_color(if search_focused { p.focus } else { p.line })
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Search, 13.0, p.muted))
        .child(kui::input_line(
            ui, s.search_ed,
            kui::tr(ui, "Filter companies or owners…", "筛选客户或负责人…"),
            12.5, 22.0, p.ink, p.faint, p.accent_soft,
        ));
    if s.search_ed.value.len > 0 {
        search_box = search_box.child(
            kui_ui::div(ui)
                .id_u64(key(base, "clear-search"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Clear search", "清除搜索"))
                .tab_index(0)
                .size(16.0)
                .flex_none()
                .rounded(4.0)
                .hover_bg(p.hover)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
        );
    }

    // Table / Board segmented mode switcher with pro_pill_indicator
    let is_table = s.display_mode == CrmDisplayMode.Table;
    let mode_surface = key(base, "mode-strip");
    let mode_tbl_eid = key(base, "mode-table");
    let mode_brd_eid = key(base, "mode-board");
    let mode_sel_eid = if is_table { mode_tbl_eid } else { mode_brd_eid };
    let mode_ready = ui.bounds_of(mode_surface).size.width >= 1.0 && ui.bounds_of(mode_sel_eid).size.height >= 1.0;

    var tbl_btn = kui_ui::div(ui)
        .id_u64(mode_tbl_eid)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Table view", "表格视图"))
        .tab_index(0)
        .relative()
        .size(24.0)
        .rounded(5.0)
        .bg(if is_table && !mode_ready { p.card } else { kgpui::transparent_black() })
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui::pro_icon(ui, kui::ProIcon.List, 14.0, if is_table { p.ink } else { p.muted }));
    if !is_table { tbl_btn = tbl_btn.hover_bg(p.hover); }

    var brd_btn = kui_ui::div(ui)
        .id_u64(mode_brd_eid)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Pipeline board", "看板视图"))
        .tab_index(0)
        .relative()
        .size(24.0)
        .rounded(5.0)
        .bg(if !is_table && !mode_ready { p.card } else { kgpui::transparent_black() })
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui::pro_icon(ui, kui::ProIcon.Grid, 14.0, if !is_table { p.ink } else { p.muted }));
    if is_table { brd_btn = brd_btn.hover_bg(p.hover); }

    let mode_switch = kui_ui::div(ui)
        .id_u64(mode_surface)
        .relative()
        .h(28.0)
        .p(2.0)
        .rounded(7.0)
        .bg(p.chip)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, mode_surface, mode_sel_eid, 5.0, p.card, p.line, true))
        .child(tbl_btn)
        .child(brd_btn);

    let add_lbl = if s.active_view == CrmView.Deals {
        kui::tr(ui, "New deal", "新建商机")
    } else {
        kui::tr(ui, "Add company", "添加公司")
    };
    let add_btn = kui_ui::div(ui)
        .id_u64(key(base, "open-composer"))
        .role(kgpui::Role.Button)
        .aria_label(add_lbl)
        .tab_index(0)
        .h(28.0)
        .px_pad(9.0)
        .rounded(7.0)
        .bg(p.primary)
        .hover_bg(kui::pro_mix_color(p.primary, p.on_primary, 0.12))
        .focus_ring(p.focus)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(5.0)
        .cursor_pointer()
        .child(kui::pro_icon(ui, kui::ProIcon.Plus, 13.0, p.on_primary))
        .child(kui_ui::text_el(ui, add_lbl).text_size(12.5).font_medium().text_color(p.on_primary).whitespace_nowrap());

    var wrap = kui_ui::div(ui).w_full().flex_col();
    if show_deals_kpi || kpi_amt > 0.001 {
        let kpi_row = kui_ui::div(ui)
            .w_full()
            .px_pad(12.0)
            .pb(10.0)
            .flex_row()
            .flex_wrap()
            .gap(8.0)
            .child(render_kpi_card(ui, kui::tr(ui, "Total pipeline", "总漏斗金额"), str("$", format_thousands(metrics.total_pipeline)), "Q1", kui::ProTone.Blue, compact, p))
            .child(render_kpi_card(ui, kui::tr(ui, "Weighted forecast", "加权预测"), str("$", format_thousands(metrics.weighted_forecast)), "Prob.", kui::ProTone.Purple, compact, p))
            .child(render_kpi_card(ui, kui::tr(ui, "Closed won", "已赢单"), str("$", format_thousands(metrics.closed_won)), "+14%", kui::ProTone.Green, compact, p))
            .child(render_kpi_card(ui, kui::tr(ui, "Open deals", "活跃商机"), str(metrics.active_count, " ", kui::tr(ui, "active", "进行中")), "Live", kui::ProTone.Neutral, compact, p));
        wrap = wrap.child(kui::pro_fold(ui, key(base, "deals-kpi-fold"), kpi_amt, 68.0, kpi_row));
    }

    wrap.child(
        kui_ui::div(ui)
            .w_full()
            .px_pad(12.0)
            .pb(10.0)
            .flex_row()
            .flex_wrap()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(stage_pills)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(search_box)
                    .child(mode_switch)
                    .child(add_btn)
            )
    )
}

fn render_composer(s: const CrmScreen&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let owner_name = owner_at(s.composer_owner_idx);
    let stage = s.composer_stage;

    let name_box = kui_ui::div(ui)
        .h(28.0)
        .w(156.0)
        .px_pad(8.0)
        .rounded(6.0)
        .bg(p.panel)
        .border_1()
        .border_color(if ui.is_focused(s.new_name_ed.id) { p.focus } else { p.line })
        .flex_row()
        .items_center()
        .child(kui::input_line(ui, s.new_name_ed, kui::tr(ui, "Company name", "公司名称"), 12.5, 22.0, p.ink, p.faint, p.accent_soft));

    let dom_box = kui_ui::div(ui)
        .h(28.0)
        .w(126.0)
        .px_pad(8.0)
        .rounded(6.0)
        .bg(p.panel)
        .border_1()
        .border_color(if ui.is_focused(s.new_domain_ed.id) { p.focus } else { p.line })
        .flex_row()
        .items_center()
        .child(kui::input_line(ui, s.new_domain_ed, "acme.com", 12.5, 22.0, p.ink, p.faint, p.accent_soft));

    let val_box = kui_ui::div(ui)
        .h(28.0)
        .w(96.0)
        .px_pad(8.0)
        .rounded(6.0)
        .bg(p.panel)
        .border_1()
        .border_color(if ui.is_focused(s.new_value_ed.id) { p.focus } else { p.line })
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(kui_ui::text_el(ui, "$").text_size(12.0).text_color(p.muted))
        .child(kui::input_line(ui, s.new_value_ed, "25,000", 12.5, 22.0, p.ink, p.faint, p.accent_soft));

    let stage_btn = kui_ui::div(ui)
        .id_u64(key(base, "cmp-stage"))
        .role(kgpui::Role.Button)
        .aria_label(label(stage, ui))
        .tab_index(0)
        .h(28.0)
        .px_pad(8.0)
        .rounded(6.0)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(5.0)
        .cursor_pointer()
        .child(render_dtc_tag(ui, label(stage, ui), tag_tone(stage), p))
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.muted));

    let owner_btn = kui_ui::div(ui)
        .id_u64(key(base, "cmp-owner"))
        .role(kgpui::Role.Button)
        .aria_label(owner_name)
        .tab_index(0)
        .h(28.0)
        .px_pad(8.0)
        .rounded(6.0)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(6.0)
        .cursor_pointer()
        .child(kui::pro_person_avatar(ui, owner_name, 16.0))
        .child(kui_ui::text_el(ui, owner_name).text_size(12.5).text_color(p.ink).whitespace_nowrap())
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.muted));

    let cancel_btn = kui_ui::div(ui)
        .id_u64(key(base, "cmp-cancel"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Cancel", "取消"))
        .tab_index(0)
        .h(28.0)
        .px_pad(9.0)
        .rounded(7.0)
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .cursor_pointer()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Cancel", "取消")).text_size(12.5).font_medium().text_color(p.text).whitespace_nowrap());

    let save_btn = kui_ui::div(ui)
        .id_u64(key(base, "cmp-save"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Save", "保存"))
        .tab_index(0)
        .h(28.0)
        .px_pad(9.0)
        .rounded(7.0)
        .bg(p.primary)
        .hover_bg(kui::pro_mix_color(p.primary, p.on_primary, 0.12))
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(5.0)
        .cursor_pointer()
        .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.on_primary))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Save", "保存")).text_size(12.5).font_medium().text_color(p.on_primary).whitespace_nowrap());

    kui_ui::div(ui)
        .w_full()
        .px_pad(12.0)
        .pb(10.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .p(10.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(8.0)
                .child(name_box)
                .child(dom_box)
                .child(val_box)
                .child(stage_btn)
                .child(owner_btn)
                .child(kui_ui::div(ui).flex_1().min_w_0())
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(cancel_btn)
                        .child(save_btn)
                )
        )
}

fn render_header_col(
    s: const CrmScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    col_idx: i64,
    spec: ColSpec,
    p: kui::ProPalette,
) -> kui_ui::El {
    let active = s.has_sort && s.sort_col == col_idx;
    let icon_el = if spec.use_svg {
        kui::pro_svg(ui, spec.svg, 14.0, 24.0, p.muted)
    } else {
        kui::pro_icon(ui, spec.icon, 14.0, p.muted)
    };
    var btn = kui_ui::div(ui)
        .id_u64(kui_ui::eid_index(key(base, "th"), col_idx))
        .role(kgpui::Role.Button)
        .aria_label(spec.label)
        .tab_index(0)
        .w_full()
        .h(28.0)
        .px_pad(6.0)
        .rounded(6.0)
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(6.0)
        .cursor_pointer()
        .child(icon_el)
        .child(kui_ui::text_el(ui, spec.label).flex_1().min_w_0().truncate().text_size(12.0).font_medium().text_color(if active { p.ink } else { p.text }));
    if active {
        let arrow = if s.sort_dir == SortDir.Asc { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown };
        btn = btn.child(kui::pro_icon(ui, arrow, 12.0, p.blue));
    }
    kui_ui::div(ui)
        .w_pct(spec.weight)
        .min_w_0()
        .h_full()
        .px_pad(6.0)
        .flex_row()
        .items_center()
        .child(btn)
}

fn render_table_header(s: const CrmScreen&, ui: kui_ui::Ui&, base: u64, visible: const i64[:], p: kui::ProPalette) -> kui_ui::El {
    var all_checked = visible.len > 0;
    var some_checked = false;
    for vi in 0..visible.len {
        if is_row_selected(s, s.companies[visible[vi]].id) {
            some_checked = true;
        } else {
            all_checked = false;
        }
    }

    let ncols = col_count_for_view(s.active_view);
    var cols_wrap = kui_ui::div(ui).flex_1().min_w_0().h_full().flex_row().items_center();
    for ci in 0..ncols {
        let sp = col_spec(s.active_view, ci, ui);
        cols_wrap = cols_wrap.child(render_header_col(s, ui, base, ci, sp, p));
    }

    kui_ui::div(ui)
        .h(36.0)
        .w_full()
        .flex_none()
        .flex_row()
        .items_center()
        .child(
            kui_ui::div(ui)
                .w(38.0)
                .h_full()
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .child(render_checkbox(ui, key(base, "chk-all"), kui::tr(ui, "Select all rows", "全选所有行"), all_checked, some_checked && !all_checked, p))
        )
        .child(cols_wrap)
}

fn render_skeleton_row(view: CrmView, ui: kui_ui::Ui&, row_idx: i64, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let widths: f32[56] = [
        72.0, 68.0, 62.0, 64.0, 46.0, 66.0, 42.0,
        64.0, 54.0, 66.0, 74.0, 42.0, 56.0, 58.0,
        60.0, 46.0, 60.0, 64.0, 48.0, 36.0, 38.0,
        58.0, 58.0, 64.0, 56.0, 54.0, 56.0, 38.0,
        66.0, 72.0, 70.0, 74.0, 38.0, 34.0, 38.0,
        56.0, 84.0, 62.0, 56.0, 46.0, 56.0, 38.0,
        68.0, 68.0, 72.0, 64.0, 46.0, 56.0, 38.0,
        68.0, 36.0, 74.0, 68.0, 44.0, 34.0, 44.0,
    ];
    let ph = fract_f32(phase + row_idx * 0.06);
    let ncols = col_count_for_view(view);
    var cols_el = kui_ui::div(ui).flex_1().min_w_0().h_full().flex_row().items_center();
    for ci in 0..ncols {
        let sp = col_spec(view, ci, ui);
        let bw = widths[row_idx * 7 + ci];
        var cell = kui_ui::div(ui).w_pct(sp.weight).min_w_0().px_pad(12.0).flex_row().items_center().gap(8.0);
        if ci == 0 {
            cell = cell.child(kui::pro_skeleton_bar_shimmer(ui, 16.0, 16.0, 4.5, ph));
        }
        cell = cell.child(kui::pro_skeleton_bar_shimmer(ui, bw, if ci == 1 || ci == 5 { 18.0 } else { 11.0 }, 5.0, ph));
        cols_el = cols_el.child(cell);
    }

    kui_ui::div(ui)
        .h(40.0)
        .w_full()
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .child(
            kui_ui::div(ui)
                .w(38.0)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_skeleton_bar_shimmer(ui, 14.0, 14.0, 4.0, ph))
        )
        .child(cols_el)
}

fn render_skeleton_table(s: const CrmScreen&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let phase: f32 = if reduced {
        0.25
    } else {
        ui.request_animation_frame();
        fract_f32(max(0.0, (kui_ui::now_secs() - s.boot_at) as f32) * 0.75)
    };

    let empty_vis: i64[0] = [];
    var wrap = kui_ui::div(ui)
        .w_full()
        .min_w(660.0)
        .flex_col()
        .child(render_table_header(s, ui, base, empty_vis, p));

    for ri in 0..8 {
        wrap = wrap.child(render_skeleton_row(s.active_view, ui, ri, phase, p));
    }

    wrap.child(
        kui_ui::div(ui)
            .h(44.0)
            .w_full()
            .px_pad(16.0)
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_between()
            .child(kui::pro_skeleton_bar_shimmer(ui, 68.0, 12.0, 5.0, phase))
            .child(kui::pro_skeleton_bar_shimmer(ui, 124.0, 10.0, 5.0, phase))
    )
}

fn render_cell_content(s: const CrmScreen&, ui: kui_ui::Ui&, base: u64, company_idx: i64, col: i64, p: kui::ProPalette) -> kui_ui::El {
    let c = s.companies[company_idx];
    let underline_c = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.22) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.16) };

    if s.active_view == CrmView.Contacts {
        if col == 0 {
            return kui_ui::div(ui).flex_row().items_center().gap(8.0).min_w_0()
                .child(kui::pro_person_avatar(ui, c.contact, 18.0))
                .child(kui_ui::text_el(ui, c.contact).flex_1().min_w_0().truncate().text_size(13.0).font_medium().text_color(p.ink));
        }
        if col == 1 {
            return kui_ui::div(ui).flex_row().items_center().gap(8.0).min_w_0()
                .child(render_company_logo(ui, c.id, c.name, 16.0, p))
                .child(kui_ui::text_el(ui, c.name).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.ink));
        }
        if col == 2 {
            return kui_ui::div(ui).border_b_1().border_color(underline_c).min_w_0()
                .child(kui_ui::text_el(ui, c.contact_email).truncate().text_size(13.0).text_color(p.text));
        }
        if col == 3 {
            return kui_ui::text_el(ui, c.contact_role).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.text);
        }
        if col == 4 {
            return kui_ui::text_el(ui, c.owner).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.text);
        }
        return kui_ui::text_el(ui, c.last_contact).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.text);
    }

    if s.active_view == CrmView.Renewals {
        if col == 0 {
            return kui_ui::div(ui).flex_row().items_center().gap(8.0).min_w_0()
                .child(render_company_logo(ui, c.id, c.name, 16.0, p))
                .child(kui_ui::text_el(ui, c.name).flex_1().min_w_0().truncate().text_size(13.0).font_medium().text_color(p.ink));
        }
        if col == 1 {
            return kui_ui::text_el(ui, format_thousands(c.value)).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.text);
        }
        if col == 2 {
            return kui_ui::text_el(ui, c.renewal_date).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.text);
        }
        if col == 3 {
            return render_dtc_tag(ui, label(c.stage, ui), tag_tone(c.stage), p);
        }
        if col == 4 {
            return kui_ui::div(ui).flex_row().items_center().gap(6.0).min_w_0()
                .child(kui::pro_person_avatar(ui, c.owner, 16.0))
                .child(kui_ui::text_el(ui, c.owner).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.text));
        }
        return kui_ui::text_el(ui, c.next_step).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.text);
    }

    // Companies & Deals views
    if col == 0 {
        let is_inspected = s.has_inspector && s.inspector_id == c.id;
        let show_insp = is_inspected || (s.has_active_cell && s.active_row == company_idx);
        var cell0 = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .items_center()
            .gap(8.0)
            .min_w_0()
            .child(render_company_logo(ui, c.id, c.name, 16.0, p))
            .child(kui_ui::text_el(ui, c.name).flex_1().min_w_0().truncate().text_size(13.0).font_medium().text_color(p.ink));
        if show_insp {
            cell0 = cell0.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_child(key(base, "insp"), c.id))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Inspect company", "查看客户详情"))
                    .tab_index(0)
                    .size(20.0)
                    .rounded(5.0)
                    .flex_none()
                    .hover_bg(p.chip_hover)
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.SidebarRight, 12.0, p.muted))
            );
        }
        return cell0;
    }
    if col == 1 {
        return render_dtc_tag(ui, c.category, category_tone(c.category), p);
    }
    if col == 2 {
        return kui_ui::div(ui).border_b_1().border_color(underline_c).min_w_0()
            .child(kui_ui::text_el(ui, c.domain).truncate().text_size(13.0).text_color(p.text));
    }
    if col == 3 {
        return kui_ui::text_el(ui, c.owner).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.text);
    }
    if col == 4 {
        return kui_ui::text_el(ui, format_thousands(c.value)).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.text);
    }
    if col == 5 {
        return render_dtc_tag(ui, label(c.stage, ui), tag_tone(c.stage), p);
    }
    kui_ui::text_el(ui, c.last_contact).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.text)
}

fn render_table_cell(
    s: const CrmScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    company_idx: i64,
    col_idx: i64,
    weight: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let cid = s.companies[company_idx].id;
    let cell_eid = kui_ui::eid_index(kui_ui::eid_child(key(base, "cell"), cid), col_idx);
    let is_active = s.has_active_cell && s.active_row == company_idx && s.active_col == col_idx;
    let is_editing = s.has_editing_cell && s.editing_row == company_idx && s.editing_col == col_idx;

    let inner = if is_editing {
        kui_ui::div(ui)
            .w_full()
            .h_full()
            .flex_row()
            .items_center()
            .child(kui::input_line(ui, s.cell_ed, kui::tr(ui, "Value", "值"), 13.0, 26.0, p.ink, p.faint, p.accent_soft))
    } else {
        render_cell_content(s, ui, base, company_idx, col_idx, p)
    };

    var cell = kui_ui::div(ui)
        .id_u64(cell_eid)
        .role(kgpui::Role.Cell)
        .relative()
        .w_pct(weight)
        .min_w_0()
        .h_full()
        .px_pad(12.0)
        .flex_row()
        .items_center()
        .cursor_pointer()
        .child(inner);
    if is_active {
        cell = cell.child(
            kui_ui::div(ui)
                .absolute()
                .top(1.0)
                .right(1.0)
                .bottom(1.0)
                .left(1.0)
                .rounded(4.0)
                .border_1()
                .border_color(p.blue)
        );
    }
    cell
}

fn render_picker_option_tag(
    ui: kui_ui::Ui&,
    eid: u64,
    lbl: const u8[:],
    tone: TagTone,
    selected: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var opt = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.ListBoxOption)
        .aria_label(lbl)
        .selected(selected)
        .tab_index(0)
        .h(26.0)
        .px_pad(6.0)
        .rounded(6.0)
        .bg(if selected { p.select } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(5.0)
        .cursor_pointer()
        .child(render_dtc_tag(ui, lbl, tone, p));
    if selected {
        opt = opt.child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.blue));
    }
    opt
}

fn render_picker_option_owner(
    ui: kui_ui::Ui&,
    eid: u64,
    owner: const u8[:],
    selected: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var opt = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.ListBoxOption)
        .aria_label(owner)
        .selected(selected)
        .tab_index(0)
        .h(26.0)
        .px_pad(8.0)
        .rounded(6.0)
        .bg(if selected { p.select } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(6.0)
        .cursor_pointer()
        .child(kui::pro_person_avatar(ui, owner, 16.0))
        .child(kui_ui::text_el(ui, owner).text_size(12.5).text_color(p.ink).whitespace_nowrap());
    if selected {
        opt = opt.child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.blue));
    }
    opt
}

fn render_picker_bar(s: const CrmScreen&, ui: kui_ui::Ui&, base: u64, company_idx: i64, kind: CellPickerKind, p: kui::ProPalette) -> kui_ui::El {
    if company_idx < 0 || company_idx >= s.companies.len { return kui_ui::div(ui); }
    let comp = s.companies[company_idx];
    var row = kui_ui::div(ui)
        .w_full()
        .px_pad(46.0)
        .py_pad(6.0)
        .bg(p.subtle)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(6.0);

    if kind == CellPickerKind.Stage {
        let all_st = stage_all();
        for si in 0..6 {
            let st = all_st[si];
            row = row.child(render_picker_option_tag(ui, kui_ui::eid_child(key(base, "pick-st"), as_str(st)), label(st, ui), tag_tone(st), comp.stage == st, p));
        }
    } else if kind == CellPickerKind.Category {
        for ci in 0..7 {
            let cat = category_at(ci);
            row = row.child(render_picker_option_tag(ui, kui_ui::eid_child(key(base, "pick-cat"), cat), cat, category_tone(cat), comp.category == cat, p));
        }
    } else {
        for oi in 0..4 {
            let own = owner_at(oi);
            row = row.child(render_picker_option_owner(ui, kui_ui::eid_child(key(base, "pick-own"), own), own, comp.owner == own, p));
        }
    }

    let close_btn = kui_ui::div(ui)
        .id_u64(key(base, "close-picker"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Close picker", "关闭选择器"))
        .tab_index(0)
        .size(22.0)
        .flex_none()
        .rounded(6.0)
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.Close, 12.0, p.muted));

    row.child(kui_ui::div(ui).flex_1().min_w_0()).child(close_btn)
}

fn render_table_row(
    s: const CrmScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    company_idx: i64,
    selected_tint: kgpui::Hsla,
    row_hover: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let c = s.companies[company_idx];
    let is_chk = is_row_selected(s, c.id);
    let ncols = col_count_for_view(s.active_view);

    var cells_wrap = kui_ui::div(ui).flex_1().min_w_0().h_full().flex_row().items_center();
    for ci in 0..ncols {
        let sp = col_spec(s.active_view, ci, ui);
        cells_wrap = cells_wrap.child(render_table_cell(s, ui, base, company_idx, ci, sp.weight, p));
    }

    var row_el = kui_ui::div(ui)
        .h(40.0)
        .w_full()
        .flex_none()
        .border_t_1()
        .border_color(p.line)
        .bg(if is_chk { selected_tint } else { kgpui::transparent_black() })
        .flex_row()
        .items_center();
    if !is_chk { row_el = row_el.hover_bg(row_hover); }
    row_el
        .child(
            kui_ui::div(ui)
                .w(38.0)
                .h_full()
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .child(render_checkbox(ui, kui_ui::eid_child(key(base, "chk"), c.id), str("Select ", c.name), is_chk, false, p))
        )
        .child(cells_wrap)
}

fn render_data_table(s: const CrmScreen&, ui: kui_ui::Ui&, base: u64, visible: const i64[:], p: kui::ProPalette) -> kui_ui::El {
    let selected_tint = if p.dark { kgpui::hsla(218.0 / 360.0, 1.0, 0.65, 0.14) } else { kgpui::hsla(215.0 / 360.0, 1.0, 0.44, 0.05) };
    let row_hover = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.025) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.015) };

    var tbl = kui_ui::div(ui)
        .w_full()
        .min_w(660.0)
        .flex_col()
        .child(render_table_header(s, ui, base, visible, p));

    for vi in 0..visible.len {
        let cidx = visible[vi];
        tbl = tbl.child(render_table_row(s, ui, base, cidx, selected_tint, row_hover, p));
        if s.has_picker_cell && s.picker_row == cidx {
            tbl = tbl.child(render_picker_bar(s, ui, base, cidx, s.picker_kind, p));
        }
    }

    // Table footer: bulk actions or + Add row + summary
    let sel_n = s.selected_rows.len;
    let add_lbl = if s.active_view == CrmView.Contacts {
        kui::tr(ui, "Add contact", "添加联系人")
    } else if s.active_view == CrmView.Deals {
        kui::tr(ui, "Add deal", "添加商机")
    } else {
        kui::tr(ui, "Add row", "添加行")
    };

    let left_foot = if sel_n > 0 {
        let cl_btn = kui_ui::div(ui)
            .id_u64(key(base, "bulk-clear"))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Clear", "取消选择"))
            .tab_index(0)
            .h(26.0)
            .px_pad(9.0)
            .rounded(7.0)
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .cursor_pointer()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Clear", "取消选择")).text_size(12.5).font_medium().text_color(p.text).whitespace_nowrap());
        let del_btn = kui_ui::div(ui)
            .id_u64(key(base, "bulk-delete"))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Delete", "删除"))
            .tab_index(0)
            .h(26.0)
            .px_pad(9.0)
            .rounded(7.0)
            .bg(p.red_soft)
            .hover_bg(p.red.opacity(0.22))
            .border_1()
            .border_color(p.red.opacity(0.28))
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .gap(5.0)
            .cursor_pointer()
            .child(kui::pro_icon(ui, kui::ProIcon.Trash, 13.0, p.red_ink))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Delete", "删除")).text_size(12.5).font_medium().text_color(p.red_ink).whitespace_nowrap());
        kui_ui::div(ui)
            .pl(8.0)
            .flex_row()
            .items_center()
            .gap(4.0)
            .child(kui_ui::text_el(ui, str(sel_n, " ", kui::tr(ui, "selected", "项已选"))).mr(6.0).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
            .child(cl_btn)
            .child(del_btn)
    } else {
        kui_ui::div(ui)
            .id_u64(key(base, "add-row"))
            .role(kgpui::Role.Button)
            .aria_label(add_lbl)
            .tab_index(0)
            .h(28.0)
            .pl(8.0)
            .pr(10.0)
            .rounded(6.0)
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .gap(6.0)
            .cursor_pointer()
            .child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.0, p.muted))
            .child(kui_ui::text_el(ui, add_lbl).text_size(13.0).font_medium().text_color(p.text).whitespace_nowrap())
    };

    var sel_sum: i64 = 0;
    if sel_n > 0 {
        for c in s.companies {
            if is_row_selected(s, c.id) { sel_sum += c.value; }
        }
    }
    let right_summary: u8[>..] = if sel_n > 0 {
        str("$", format_thousands(sel_sum), " ", kui::tr(ui, "total", "合计"))
    } else {
        str(kui::tr(ui, "Double-click a cell to edit", "双击单元格即可编辑"))
    };

    tbl.child(
        kui_ui::div(ui)
            .min_h(44.0)
            .w_full()
            .pl(8.0)
            .pr(16.0)
            .py_pad(8.0)
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(12.0)
            .child(left_foot)
            .child(kui_ui::text_el(ui, right_summary).text_size(12.0).text_color(p.muted).whitespace_nowrap())
    )
}

fn render_board_card(s: const CrmScreen&, ui: kui_ui::Ui&, base: u64, company_idx: i64, p: kui::ProPalette) -> kui_ui::El {
    let c = s.companies[company_idx];
    let is_sel = s.has_inspector && s.inspector_id == c.id;
    kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(key(base, "bd-card"), c.id))
        .role(kgpui::Role.Button)
        .aria_label(c.name)
        .tab_index(0)
        .p(10.0)
        .rounded(9.0)
        .bg(p.panel)
        .border_1()
        .border_color(if is_sel { p.blue } else { p.line })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_col()
        .gap(7.0)
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(7.0)
                .child(kui::pro_app_tile(ui, c.name, 20.0))
                .child(kui_ui::text_el(ui, c.name).flex_1().min_w_0().truncate().text_size(13.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, str("$", format_thousands(c.value))).flex_none().text_size(12.0).font_semibold().text_color(p.strong).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(6.0)
                .child(render_dtc_tag(ui, c.category, category_tone(c.category), p))
                .child(kui_ui::text_el(ui, str(probability(c.stage), "%")).text_size(11.5).text_color(p.muted).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .pt(4.0)
                .border_t_1()
                .border_color(p.line_soft)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .child(kui::pro_person_avatar(ui, c.owner, 16.0))
                        .child(kui_ui::text_el(ui, c.owner).flex_1().min_w_0().truncate().text_size(11.5).text_color(p.text))
                )
                .child(kui_ui::text_el(ui, c.last_contact).flex_none().text_size(11.0).text_color(p.faint).whitespace_nowrap())
        )
}

fn render_board_col(s: const CrmScreen&, ui: kui_ui::Ui&, base: u64, st: CrmStage, visible: const i64[:], p: kui::ProPalette) -> kui_ui::El {
    var stage_sum: i64 = 0;
    var cards = kui_ui::div(ui).w_full().flex_col().gap(8.0);
    for vi in 0..visible.len {
        let cidx = visible[vi];
        if s.companies[cidx].stage == st {
            stage_sum += s.companies[cidx].value;
            cards = cards.child(render_board_card(s, ui, base, cidx, p));
        }
    }
    kui_ui::div(ui)
        .flex_1()
        .min_w(152.0)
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
                .child(render_dtc_tag(ui, label(st, ui), tag_tone(st), p))
                .child(kui_ui::text_el(ui, str("$", format_thousands(stage_sum))).text_size(11.5).text_color(p.muted).whitespace_nowrap())
        )
        .child(cards)
}

fn render_pipeline_board(s: const CrmScreen&, ui: kui_ui::Ui&, base: u64, visible: const i64[:], p: kui::ProPalette) -> kui_ui::El {
    let stages: CrmStage[5] = [
        CrmStage.New, CrmStage.Qualified, CrmStage.Proposal, CrmStage.Negotiation, CrmStage.Won,
    ];
    var board = kui_ui::div(ui)
        .w_full()
        .p(12.0)
        .min_w(820.0)
        .flex_row()
        .items_start()
        .gap(10.0);
    for si in 0..5 {
        board = board.child(render_board_col(s, ui, base, stages[si], visible, p));
    }
    board
}

fn render_empty_for_view(s: const CrmScreen&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let icon = match s.active_view {
        Companies => kui::ProIcon.Building,
        Deals => kui::ProIcon.Coins,
        Contacts => kui::ProIcon.Users,
        Renewals => kui::ProIcon.Refresh,
    };
    let title = match s.active_view {
        Companies => kui::tr(ui, "No companies yet", "暂无客户记录"),
        Deals => kui::tr(ui, "No deals yet", "暂无商机"),
        Contacts => kui::tr(ui, "No contacts yet", "暂无联系人"),
        Renewals => kui::tr(ui, "No renewals yet", "暂无续约合同"),
    };
    let caption = match s.active_view {
        Companies => kui::tr(ui, "Add your first company to track pipeline value, owners and touchpoints.", "添加首家客户以跟进商机金额、负责人与最近互动。"),
        Deals => kui::tr(ui, "Create a deal to forecast revenue across qualification, proposal and close.", "创建商机以预测从线索验证到成交的各阶段收入。"),
        Contacts => kui::tr(ui, "Add decision-makers and champions linked to your target accounts.", "添加与目标客户关联的决策人与关键联系人。"),
        Renewals => kui::tr(ui, "Track upcoming contract renewals, expansion potential and account health.", "跟踪即将到期的续约合同、增购空间与客户健康度。"),
    };
    let cta_lbl = match s.active_view {
        Companies => kui::tr(ui, "Add company", "添加公司"),
        Deals => kui::tr(ui, "Add deal", "添加商机"),
        Contacts => kui::tr(ui, "Add contact", "添加联系人"),
        Renewals => kui::tr(ui, "Add renewal", "添加续约"),
    };

    let cta_btn = kui_ui::div(ui)
        .id_u64(key(base, "empty-add"))
        .role(kgpui::Role.Button)
        .aria_label(cta_lbl)
        .tab_index(0)
        .h(30.0)
        .px_pad(12.0)
        .rounded(7.0)
        .bg(p.primary)
        .hover_bg(kui::pro_mix_color(p.primary, p.on_primary, 0.12))
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui_ui::text_el(ui, cta_lbl).text_size(12.5).font_medium().text_color(p.on_primary).whitespace_nowrap());

    kui_ui::div(ui)
        .w_full()
        .min_h(320.0)
        .p(24.0)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(12.0)
        .child(kui::pro_empty_state(ui, icon, title, caption))
        .child(cta_btn)
}

fn render_no_matches_empty(ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let rst_btn = kui_ui::div(ui)
        .id_u64(key(base, "reset-filters"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Reset filters", "重置筛选"))
        .tab_index(0)
        .h(28.0)
        .px_pad(10.0)
        .rounded(7.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Reset filters", "重置筛选")).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap());

    kui_ui::div(ui)
        .w_full()
        .min_h(280.0)
        .p(24.0)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(12.0)
        .child(kui::pro_empty_state(
            ui,
            kui::ProIcon.Filter,
            kui::tr(ui, "No matching records", "没有匹配的客户记录"),
            kui::tr(ui, "Try clearing your stage filter or search query.", "请尝试清除阶段筛选或搜索关键词。"),
        ))
        .child(rst_btn)
}

// --- Inspector Panel Content (bound into AppShell::inspector_panel) ---

fn render_insp_stage_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    st: CrmStage,
    selected: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label(st, ui))
        .selected(selected)
        .tab_index(0)
        .relative()
        .p(2.0)
        .rounded(7.0)
        .border_1()
        .border_color(if selected && !pill_ready { p.blue } else { kgpui::transparent_black() })
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(render_dtc_tag(ui, label(st, ui), tag_tone(st), p))
}

fn render_note_card(ui: kui_ui::Ui&, base: u64, idx: i64, note: const CrmActivityNote&, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(kui_ui::eid_index(key(base, "note"), idx))
        .w_full()
        .p(10.0)
        .rounded(9.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(kui::pro_person_avatar(ui, note.author, 16.0))
                        .child(kui_ui::text_el(ui, note.author).text_size(12.0).font_medium().text_color(p.ink))
                )
                .child(kui_ui::text_el(ui, note.timestamp).text_size(11.0).text_color(p.faint).whitespace_nowrap())
        )
        .child(kui_ui::text_el(ui, note.summary).text_size(12.5).line_height(18.0).text_color(p.text))
}

fn render_inspector_body(s: const CrmScreen&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El, const u8[:], bool {
    if !s.has_inspector { return kui_ui::div(ui), "", false; }
    let cidx = find_company_idx(s, s.inspector_id);
    if cidx < 0 { return kui_ui::div(ui), "", false; }
    let comp = s.companies[cidx];

    let header_card = kui_ui::div(ui)
        .w_full()
        .p(12.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(kui::pro_app_tile(ui, comp.name, 34.0))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, comp.name).text_size(15.0).font_semibold().text_color(p.strong).truncate())
                .child(kui_ui::text_el(ui, str(comp.domain, " · ", comp.category)).text_size(12.0).text_color(p.muted).truncate())
        )
        .child(kui_ui::text_el(ui, str("$", format_thousands(comp.value))).flex_none().text_size(14.0).font_semibold().text_color(p.strong).whitespace_nowrap());

    let st_surface = key(base, "insp-st-strip");
    let st_sel_eid = kui_ui::eid_child(key(base, "insp-st"), as_str(comp.stage));
    let st_ready = ui.bounds_of(st_surface).size.width >= 1.0 && ui.bounds_of(st_sel_eid).size.height >= 1.0;

    var stage_grid = kui_ui::div(ui)
        .id_u64(st_surface)
        .relative()
        .w_full()
        .flex_row()
        .flex_wrap()
        .gap(5.0)
        .child(kui::pro_pill_indicator(ui, st_surface, st_sel_eid, 7.0, kgpui::transparent_black(), p.blue, false));
    let all_st = stage_all();
    for si in 0..6 {
        let st = all_st[si];
        stage_grid = stage_grid.child(render_insp_stage_btn(ui, kui_ui::eid_child(key(base, "insp-st"), as_str(st)), st, comp.stage == st, st_ready, p));
    }

    let prob = probability(comp.stage);
    let prob_frac: f32 = prob / 100.0;
    let details_card = kui_ui::div(ui)
        .w_full()
        .p(11.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(9.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Primary contact", "主要联系人")).text_size(12.0).text_color(p.muted))
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui::pro_person_avatar(ui, comp.contact, 18.0))
                        .child(kui_ui::text_el(ui, comp.contact).text_size(12.5).font_medium().text_color(p.ink))
                )
        )
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Account owner", "客户负责人")).text_size(12.0).text_color(p.muted))
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui::pro_person_avatar(ui, comp.owner, 18.0))
                        .child(kui_ui::text_el(ui, comp.owner).text_size(12.5).text_color(p.ink))
                )
        )
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Next activity", "下一步跟进")).text_size(12.0).text_color(p.muted))
                .child(kui_ui::text_el(ui, comp.next_step).text_size(12.5).text_color(p.ink).truncate())
        )
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(6.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Win probability", "赢单概率")).text_size(12.0).text_color(p.muted))
                        .child(kui::pro_badge(ui, str(prob, "%"), kui::ProTone.Blue, true))
                )
                .child(kui::pro_spring_bar_keyed(
                    ui,
                    kui_ui::eid_child(key(base, "win-prob"), comp.id),
                    prob_frac,
                    p.blue,
                    p.chip,
                    5.0,
                    2.5,
                ))
        );

    let note_input_box = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .h(30.0)
        .px_pad(9.0)
        .rounded(7.0)
        .bg(p.card)
        .border_1()
        .border_color(if ui.is_focused(s.note_ed.id) { p.focus } else { p.line })
        .flex_row()
        .items_center()
        .child(kui::input_line(
            ui, s.note_ed,
            kui::tr(ui, "Log a call or note…", "记录通话或跟进备注…"),
            12.5, 24.0, p.ink, p.faint, p.accent_soft,
        ));

    let log_btn = kui_ui::div(ui)
        .id_u64(key(base, "log-note-btn"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Log", "记录"))
        .tab_index(0)
        .h(30.0)
        .px_pad(10.0)
        .rounded(7.0)
        .bg(p.primary)
        .hover_bg(kui::pro_mix_color(p.primary, p.on_primary, 0.12))
        .focus_ring(p.focus)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Log", "记录")).text_size(12.5).font_medium().text_color(p.on_primary).whitespace_nowrap());

    var notes_section = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(8.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Activity & notes", "跟进动态与备注")).text_size(11.5).font_medium().text_color(p.muted))
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(note_input_box)
                .child(log_btn)
        );
    for ni in 0..comp.notes.len {
        notes_section = notes_section.child(render_note_card(ui, base, ni, comp.notes[ni], p));
    }

    let body = kui_ui::div(ui)
        .w_full()
        .p(12.0)
        .flex_col()
        .gap(14.0)
        .child(header_card)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Pipeline stage", "商机阶段")).text_size(11.5).font_medium().text_color(p.muted))
                .child(stage_grid)
        )
        .child(details_card)
        .child(notes_section);

    let animated = kui::pro_view_transition(ui, key(base, "crm-insp-vtx"), kui_ui::eid_hash(comp.id) as i64, body);
    return animated, s.companies[cidx].name, true;
}

// --- View Tabs, Popovers & Main Page ---

fn render_view_tab(
    ui: kui_ui::Ui&,
    eid: u64,
    v: CrmView,
    selected: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var tab = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Tab)
        .aria_label(label(v, ui))
        .selected(selected)
        .tab_index(0)
        .relative()
        .h(32.0)
        .pl(10.0)
        .pr(12.0)
        .flex_none()
        .rounded(9.0)
        .bg(if selected && !pill_ready { p.chip } else { kgpui::transparent_black() })
        .flex_row()
        .items_center()
        .gap(8.0)
        .cursor_pointer()
        .focus_ring(p.focus);
    if !selected { tab = tab.hover_bg(p.hover); }
    var lbl = kui_ui::text_el(ui, label(v, ui)).text_size(13.0).text_color(if selected { p.ink } else { p.muted }).whitespace_nowrap();
    if selected { lbl = lbl.font_medium(); }
    tab.child(render_tab_badge(ui, v, p)).child(lbl)
}

fn render_saved_view_item(
    ui: kui_ui::Ui&,
    eid: u64,
    sv: const u8[:],
    checked: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var item = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.MenuItem)
        .aria_label(sv)
        .selected(checked)
        .tab_index(0)
        .relative()
        .h(30.0)
        .px_pad(10.0)
        .rounded(7.0)
        .bg(if checked && !pill_ready { p.select } else { kgpui::transparent_black() })
        .flex_row()
        .items_center()
        .justify_between()
        .cursor_pointer()
        .focus_ring(p.focus);
    if !checked { item = item.hover_bg(p.hover); }
    var lbl = kui_ui::text_el(ui, sv).text_size(13.0).text_color(if checked { p.ink } else { p.text }).whitespace_nowrap();
    if checked { lbl = lbl.font_medium(); }
    item = item.child(lbl);
    if checked { item = item.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
    item
}

fn render_page(s: CrmScreen&, ui: kui_ui::Ui&, base: u64, page_w: f32, p: kui::ProPalette) -> kui_ui::El {
    // Measure actual page width from previous frame bounds when available
    let b_page = ui.bounds_of(key(base, "page"));
    let eff_w: f32 = if b_page.size.width > 10.0 { b_page.size.width } else { page_w };
    s.measured_width = eff_w;
    let compact = eff_w < 640.0;

    // 1. Top breadcrumb bar: `Folder Sales / Head of Sales v [Star]` + conditional Undo/Redo
    var top_bar = kui_ui::div(ui)
        .h(48.0)
        .pl(if compact { 46.0 } else { 20.0 })
        .pr(16.0)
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
                .min_w_0()
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Folder, 15.0, p.muted))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Sales", "商务")).text_size(13.0).text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, "/").text_size(13.0).text_color(p.faint))
                        .child(
                            kui_ui::div(ui)
                                .id_u64(key(base, "saved-view-btn"))
                                .role(kgpui::Role.Button)
                                .aria_label(s.saved_view)
                                .tab_index(0)
                                .ml(-4.0)
                                .h(26.0)
                                .px_pad(6.0)
                                .rounded(7.0)
                                .hover_bg(p.hover)
                                .focus_ring(p.focus)
                                .flex_row()
                                .items_center()
                                .gap(4.0)
                                .cursor_pointer()
                                .child(kui_ui::text_el(ui, s.saved_view).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                                .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 13.0, p.muted))
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "fav-star"))
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Add to favorites", "添加到收藏"))
                        .tab_index(0)
                        .size(26.0)
                        .rounded(7.0)
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(if s.starred {
                            kui::pro_svg(ui, ICON_STAR_FILLED, 15.0, 24.0, p.amber)
                        } else {
                            kui::pro_icon(ui, kui::ProIcon.Star, 15.0, p.muted)
                        })
                )
        );

    if s.undo_len > 0 || s.redo_len > 0 {
        top_bar = top_bar.child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(2.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "undo-btn"))
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Undo (⌘Z)", "撤销 (⌘Z)"))
                        .tab_index(0)
                        .size(26.0)
                        .rounded(7.0)
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(kui::pro_icon(ui, kui::ProIcon.Undo, 15.0, if s.undo_len > 0 { p.muted } else { p.faint }))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "redo-btn"))
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Redo (⌘⇧Z)", "重做 (⌘⇧Z)"))
                        .tab_index(0)
                        .size(26.0)
                        .rounded(7.0)
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(kui::pro_svg(ui, ICON_REDO, 15.0, 24.0, if s.redo_len > 0 { p.muted } else { p.faint }))
                )
        );
    }

    // 2. Open views tab bar with sliding pro_pill_indicator
    let tabs_surface = key(base, "view-tabs-strip");
    let tab_sel_eid = kui_ui::eid_child(key(base, "tab"), as_id(s.active_view));
    let tab_pill_ready = ui.bounds_of(tabs_surface).size.width >= 1.0 && ui.bounds_of(tab_sel_eid).size.height >= 1.0;

    var tabs_strip = kui_ui::div(ui)
        .id_u64(tabs_surface)
        .relative()
        .flex_none()
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(kui::pro_pill_indicator(ui, tabs_surface, tab_sel_eid, 9.0, p.chip, kgpui::transparent_black(), false));
    let views = view_all();
    for vi in 0..4 {
        let v = views[vi];
        tabs_strip = tabs_strip.child(render_view_tab(ui, kui_ui::eid_child(key(base, "tab"), as_id(v)), v, v == s.active_view, tab_pill_ready, p));
    }

    let tabs_bar = kui_ui::div(ui)
        .id_u64(key(base, "tabs-scroll"))
        .overflow_x_scroll()
        .px_pad(if compact { 8.0 } else { 14.0 })
        .pb(12.0)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "new-view-btn"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "New view", "新建视图"))
                .tab_index(0)
                .size(28.0)
                .flex_none()
                .rounded(8.0)
                .bg(if s.composer_open { p.chip } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui::pro_svg(ui, ICON_NEW_VIEW, 16.0, 24.0, p.muted))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "all-views-btn"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "All views", "全部视图与筛选"))
                .tab_index(0)
                .size(28.0)
                .flex_none()
                .rounded(8.0)
                .bg(if s.toolbar_open || s.all_views_menu_open { p.chip } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui::pro_svg(ui, ICON_ALL_VIEWS, 16.0, 24.0, p.muted))
        )
        .child(kui_ui::div(ui).w(1.0).h(18.0).ml(6.0).mr(6.0).flex_none().bg(p.line))
        .child(tabs_strip);

    // 3. Toolbar & Composer animated folds
    let show_toolbar = s.active_view == CrmView.Deals
        || s.toolbar_open
        || s.display_mode == CrmDisplayMode.Board
        || !stage_filter_is_all(s.stage_filter);
    let tb_amt = kui::pro_phase(ui, key(base, "crm-toolbar-phase"), show_toolbar, 0.24, 0.18);
    let cmp_amt = kui::pro_phase(ui, key(base, "crm-composer-phase"), s.composer_open, 0.24, 0.18);

    // 4. Main table / board / empty / loading container with pro_view_transition
    let visible = filter_and_sort_companies(s.companies, s.stage_filter, s.search_ed.value, s.has_sort, s.sort_col, s.sort_dir);
    let table_inner = if s.loading {
        render_skeleton_table(s, ui, base, p)
    } else if s.empty || s.companies.len == 0 {
        render_empty_for_view(s, ui, base, p)
    } else if visible.len == 0 {
        render_no_matches_empty(ui, base, p)
    } else if s.display_mode == CrmDisplayMode.Board {
        render_pipeline_board(s, ui, base, visible, p)
    } else {
        render_data_table(s, ui, base, visible, p)
    };

    let main_vtx_key: i64 = view_to_i64(s.active_view)
        + (if s.display_mode == CrmDisplayMode.Board { 10 } else { 0 })
        + stage_filter_key(s.stage_filter) * 100
        + (if s.loading { 1000 } else { 0 })
        + (if s.empty { 2000 } else { 0 });
    let table_vtx = kui::pro_view_transition(ui, key(base, "crm-main-vtx"), main_vtx_key, table_inner);

    let min_x_w: f32 = if s.loading || (!s.empty && s.companies.len > 0 && visible.len > 0) {
        if s.display_mode == CrmDisplayMode.Board && !s.loading { 820.0 } else { 660.0 }
    } else {
        0.0
    };
    var xscroll_wrap = kui_ui::div(ui)
        .id_u64(key(base, "table-xscroll"))
        .overflow_x_scroll()
        .w_full()
        .flex_row()
        .child(table_vtx.w_full().min_w(min_x_w).flex_shrink(0.0));

    let card_mx: f32 = if compact { 6.0 } else { 12.0 };
    var root = kui_ui::div(ui)
        .id_u64(key(base, "page"))
        .relative()
        .size_full()
        .min_h_0()
        .pb(if compact { 6.0 } else { 12.0 })
        .flex_col()
        .child(top_bar)
        .child(tabs_bar);

    if show_toolbar || tb_amt > 0.001 {
        let tb_est: f32 = if s.active_view == CrmView.Deals { 114.0 } else { 44.0 };
        root = root.child(kui::pro_fold(ui, key(base, "crm-toolbar-fold"), tb_amt, tb_est, render_kpi_and_toolbar(s, ui, base, compact, p)));
    }
    if s.composer_open || cmp_amt > 0.001 {
        root = root.child(kui::pro_fold(ui, key(base, "crm-composer-fold"), cmp_amt, 56.0, render_composer(s, ui, base, p)));
    }

    root = root.child(
        kui_ui::div(ui)
            .id_u64(key(base, "table-card"))
            .role(kgpui::Role.TabPanel)
            .flex_1()
            .min_h_0()
            .ml(card_mx)
            .mr(card_mx)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .overflow_y_scroll()
            .flex_col()
            .child(xscroll_wrap)
    );

    // 5. Saved-view dropdown popover (`Head of Sales` menu) with pro_phase + click-outside scrim + pro_pill_indicator
    let sv_amt = kui::pro_phase(ui, key(base, "saved-view-pres"), s.saved_view_menu_open, 0.18, 0.12);
    if s.saved_view_menu_open || sv_amt > 0.001 {
        let sv_surface = key(base, "sv-strip");
        let sv_sel_eid = kui_ui::eid_child(key(base, "sv"), s.saved_view);
        let sv_ready = ui.bounds_of(sv_surface).size.width >= 1.0 && ui.bounds_of(sv_sel_eid).size.height >= 1.0;

        var sv_list = kui_ui::div(ui)
            .id_u64(sv_surface)
            .relative()
            .w_full()
            .flex_col()
            .gap(1.0)
            .child(kui::pro_pill_indicator(ui, sv_surface, sv_sel_eid, 7.0, p.select, kgpui::transparent_black(), false));
        for si in 0..4 {
            let sv_name = saved_view_at(si);
            sv_list = sv_list.child(render_saved_view_item(ui, kui_ui::eid_child(key(base, "sv"), sv_name), sv_name, s.saved_view == sv_name, sv_ready, p));
        }

        var sv_pop = kui_ui::div(ui)
            .role(kgpui::Role.Menu)
            .absolute()
            .top(42.0 - 5.0 * (1.0 - sv_amt))
            .left(if compact { 76.0 } else { 58.0 })
            .w(196.0)
            .p(4.0)
            .rounded(11.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .opacity(sv_amt)
            .flex_col()
            .gap(1.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Saved views", "已保存视图")).px_pad(10.0).py_pad(5.0).text_size(11.5).font_medium().text_color(p.faint))
            .child(sv_list);
        if s.saved_view_menu_open {
            sv_pop = sv_pop.id_u64(key(base, "saved-view-pop"));
        }

        var sv_layer = kui_ui::div(ui).absolute().overlay().z_index(20).inset_0().child(sv_pop);
        if s.saved_view_menu_open {
            sv_layer = sv_layer.id_u64(key(base, "saved-view-scrim"));
        }
        root = root.child(sv_layer);
    }

    // 6. All-views & display menu popover with pro_phase + click-outside scrim
    let av_amt = kui::pro_phase(ui, key(base, "all-views-pres"), s.all_views_menu_open, 0.18, 0.12);
    if s.all_views_menu_open || av_amt > 0.001 {
        var av_tb = kui_ui::div(ui)
            .id_u64(key(base, "av-toggle-toolbar"))
            .role(kgpui::Role.MenuItem)
            .tab_index(0)
            .h(30.0)
            .px_pad(10.0)
            .rounded(7.0)
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .justify_between()
            .cursor_pointer()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Stage filters & search", "阶段筛选与搜索")).text_size(13.0).text_color(p.ink));
        if s.toolbar_open { av_tb = av_tb.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }

        var av_tbl = kui_ui::div(ui)
            .id_u64(key(base, "av-mode-table"))
            .role(kgpui::Role.MenuItem)
            .tab_index(0)
            .h(30.0)
            .px_pad(10.0)
            .rounded(7.0)
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .justify_between()
            .cursor_pointer()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Spreadsheet table", "电子表格视图")).text_size(13.0).text_color(p.ink));
        if s.display_mode == CrmDisplayMode.Table { av_tbl = av_tbl.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }

        var av_brd = kui_ui::div(ui)
            .id_u64(key(base, "av-mode-board"))
            .role(kgpui::Role.MenuItem)
            .tab_index(0)
            .h(30.0)
            .px_pad(10.0)
            .rounded(7.0)
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .justify_between()
            .cursor_pointer()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Pipeline board", "商机管道看板")).text_size(13.0).text_color(p.ink));
        if s.display_mode == CrmDisplayMode.Board { av_brd = av_brd.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }

        var av_pop = kui_ui::div(ui)
            .role(kgpui::Role.Menu)
            .absolute()
            .top(80.0 - 5.0 * (1.0 - av_amt))
            .left(if compact { 32.0 } else { 36.0 })
            .w(220.0)
            .p(4.0)
            .rounded(11.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .opacity(av_amt)
            .flex_col()
            .gap(1.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Display & filters", "显示与筛选")).px_pad(10.0).py_pad(5.0).text_size(11.5).font_medium().text_color(p.faint))
            .child(av_tb)
            .child(av_tbl)
            .child(av_brd);
        if s.all_views_menu_open {
            av_pop = av_pop.id_u64(key(base, "all-views-pop"));
        }

        var av_layer = kui_ui::div(ui).absolute().overlay().z_index(20).inset_0().child(av_pop);
        if s.all_views_menu_open {
            av_layer = av_layer.id_u64(key(base, "all-views-scrim"));
        }
        root = root.child(av_layer);
    }

    // 7. Bottom-right timed toast overlay
    if s.toast_msg.len > 0 {
        root = root.child(
            kui::pro_timed_toast(ui, key(base, "crm-toast"), s.toast_timer, s.toast_msg)
                .overlay()
                .z_index(28)
        );
    }

    root
}

// --- Top-Level Render (AppShell + Resizable Inspector + Standalone Support) ---

fn render(s: CrmScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    update_crm(s, ui, base);

    if s.standalone {
        return render_page(s, ui, base, ui.viewport_w, p);
    }

    let side_w = s.shell.page_sidebar_width(ui, shell_base);
    s.shell.has_work_area = false;
    let was_open = s.shell.panel_open;
    let insp_w = s.shell.page_panel_width(ui, shell_base);
    if was_open && !s.shell.panel_open {
        s.has_inspector = false;
        s.inspector_id.clear();
    }
    if was_open != s.shell.panel_open {
        ui.request_animation_frame();
    }

    // Pre-sync sidebar navigation clicks on the exact same frame for zero-lag view switching
    if ui.was_clicked(kui_ui::eid_index(shell_base, 101)) { s.active_view = CrmView.Companies; }
    else if ui.was_clicked(kui_ui::eid_index(shell_base, 102)) { s.active_view = CrmView.Contacts; }
    else if ui.was_clicked(kui_ui::eid_index(shell_base, 103)) || ui.was_clicked(kui_ui::eid_index(shell_base, 105)) { s.active_view = CrmView.Deals; }
    else if ui.was_clicked(kui_ui::eid_index(shell_base, 106)) { s.active_view = CrmView.Renewals; }

    let inset: f32 = if side_w == 0.0 { 18.0 } else if insp_w > 1.0 && ui.viewport_w >= 860.0 { 12.0 } else { 10.0 };
    let page_w = max(1.0, ui.viewport_w - side_w - insp_w - inset);
    let page = render_page(s, ui, base, page_w, p);

    var panel_idx: i32 = -1;
    if insp_w > 1.0 && ui.viewport_w >= 860.0 && s.has_inspector {
        let insp_body, insp_title, ok = render_inspector_body(s, ui, base, p);
        if ok {
            let panel = s.shell.inspector_panel(ui, shell_base, insp_title, kui::ProIcon.Building, insp_body);
            panel_idx = panel.idx;
        }
    }

    let items: kui::ShellNavItem[8] = [
        kui::ShellNavItem { id: "home", label: kui::tr(ui, "Home", "首页"), icon: kui::ProIcon.Home },
        kui::ShellNavItem { id: "companies", label: kui::tr(ui, "Companies", "公司客户"), icon: kui::ProIcon.Building, badge: "284" },
        kui::ShellNavItem { id: "contacts", label: kui::tr(ui, "Contacts", "联系人"), icon: kui::ProIcon.Users },
        kui::ShellNavItem { id: "deals", label: kui::tr(ui, "Deals", "商机"), icon: kui::ProIcon.Coins },
        kui::ShellNavItem { id: "reports", label: kui::tr(ui, "Reports", "报表"), icon: kui::ProIcon.UsageChart },
        kui::ShellNavItem { id: "new-business", label: kui::tr(ui, "New business", "新业务"), icon: kui::ProIcon.Globe },
        kui::ShellNavItem { id: "renewals", label: kui::tr(ui, "Renewals", "续约"), icon: kui::ProIcon.Refresh },
        kui::ShellNavItem { id: "partnerships", label: kui::tr(ui, "Partnerships", "合作方"), icon: kui::ProIcon.Users },
    ];
    let groups: kui::ShellNavGroup[2] = [
        kui::ShellNavGroup { heading: "", start_idx: 0, count: 5 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Pipelines", "商机管道"), start_idx: 5, count: 3 },
    ];

    let ws_name: const u8[:] = if s.workspace.len > 0 { s.workspace } else { "Acme" };
    let u_name: const u8[:] = if s.user_name.len > 0 { s.user_name } else { "Alex Morgan" };
    let u_email: const u8[:] = if s.user_email.len > 0 { s.user_email } else { "alex@acme.ai" };

    let root = s.shell.app_shell_page(
        ui, page, true, shell_base, ws_name, u_name, u_email,
        items, groups, panel_idx, insp_w,
    );

    // Sync AppShell events (Navigate -> switch CRM view; PanelOpen(false) -> clear inspector)
    if s.shell.last_event == kui::AppShellEvent.Navigate {
        let lbl = s.shell.last_event_arg;
        let prev_v = s.active_view;
        if kui::contains_ci(lbl, "deal") || kui::contains_ci(lbl, "商机") || kui::contains_ci(lbl, "new business") || kui::contains_ci(lbl, "新业务") {
            s.active_view = CrmView.Deals;
        } else if kui::contains_ci(lbl, "contact") || kui::contains_ci(lbl, "联系人") {
            s.active_view = CrmView.Contacts;
        } else if kui::contains_ci(lbl, "renewal") || kui::contains_ci(lbl, "续约") {
            s.active_view = CrmView.Renewals;
        } else if kui::contains_ci(lbl, "compan") || kui::contains_ci(lbl, "客户") {
            s.active_view = CrmView.Companies;
        }
        if s.active_view != prev_v { ui.request_animation_frame(); }
        emit_simple(s, CrmEventKind.Navigate, "", lbl);
    } else if s.shell.last_event == kui::AppShellEvent.PanelOpen && s.shell.last_event_arg == "false" {
        s.has_inspector = false;
        s.inspector_id.clear();
    }

    root
}

// --- Session-Isolated Preview Demo (previews[16] + begin_demo) ---

var previews: CrmScreen[16] = [CrmScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("crm:preview") {
        clear_undo_session(s.undo_session);
        s = new("crm");
    }
    render(s, ui)
}
