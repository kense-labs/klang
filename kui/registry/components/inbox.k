// Inbox — Single-thread orchestrator decision inbox with Decision / Pick / Approval / Question triage,
// Done/Open tabs, and multi-tab Task & Artifact work area (Document, Sheet, Code, Folder) inside AppShell.
// Source-to-source pure-K port of KUI registry/src/components/inbox.rs.

namespace kui_inbox;

import std;
import kgpui;
import math;
import engine.motion;
import engine.geom;
import engine.text;
import primitives.field;
import primitives.family;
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

let SVG_DECISION: const u8[:] = "<path d=\"M21 8.5V6.6C21 4.90294 21 4.05442 20.4728 3.52721C19.9456 3 19.0971 3 17.4 3H15.5M20 4L14.5 9.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M3 8.5V6.6C3 4.90294 3 4.05442 3.52721 3.52721C4.05442 3 4.90294 3 6.6 3H8.5M4 4L9.65686 9.65686C10.813 10.813 11.391 11.391 11.6955 12.1261C12 12.8612 12 13.6787 12 15.3137V21\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let SVG_PICK: const u8[:] = "<path d=\"M20.1088 3.89124C21.5 5.28249 21.5 7.52166 21.5 12C21.5 16.4783 21.5 18.7175 20.1088 20.1088C18.7175 21.5 16.4783 21.5 12 21.5C7.52166 21.5 5.28249 21.5 3.89124 20.1088C2.5 18.7175 2.5 16.4783 2.5 12C2.5 7.52166 2.5 5.28249 3.89124 3.89124C5.28249 2.5 7.52166 2.5 12 2.5C16.4783 2.5 18.7175 2.5 20.1088 3.89124Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M21.5 12L2.5 12\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"></path><path d=\"M12 2.5L12 21.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"></path>";
let SVG_APPROVAL: const u8[:] = "<path d=\"M22 12C22 6.47715 17.5228 2 12 2C6.47715 2 2 6.47715 2 12C2 17.5228 6.47715 22 12 22C17.5228 22 22 17.5228 22 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M8 12.5L10.5 15L16 9\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let SVG_QUESTION: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></circle><path d=\"M9.5 9.5C9.5 8.11929 10.61929 7 12 7C13.3807 7 14.5 8.11929 14.5 9.5C14.5 10.3569 14.0689 11.1131 13.4117 11.5636C12.7283 12.0319 12 12.6716 12 13.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M12.125 16.75H12M12.25 16.75C12.25 16.8881 12.1381 17 12 17C11.8619 17 11.75 16.8881 11.75 16.75C11.75 16.6119 11.8619 16.5 12 16.5C12.1381 16.5 12.25 16.6119 12.25 16.75Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let SVG_DECLINED: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-width=\"1.9\"></circle><path d=\"M15 9L9 15M9 9L15 15\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let SVG_FILE_DOC: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><path d=\"M4 6.6h4M4 8.6h2.6\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"></path>";
let SVG_FILE_SHEET: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><rect x=\"3.4\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"3.4\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect>";
let SVG_FILE_CODE: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><path d=\"M4.8 6.4L3.6 7.6L4.8 8.8M7.2 6.4L8.4 7.6L7.2 8.8\" stroke=\"currentColor\" stroke-width=\"1.05\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let SVG_FILE_FOLDER: const u8[:] = "<path d=\"M1.4 3.1c0-.72.58-1.3 1.3-1.3h1.72c.38 0 .73.19.94.5l.6.9h3.34c.72 0 1.3.58 1.3 1.3V6H1.4Z\" fill=\"currentColor\"></path><path d=\"M1 6.95C.86 6.3 1.36 5.7 2.02 5.7h7.96c.66 0 1.16.6 1.02 1.25l-.5 2.4a1.3 1.3 0 0 1-1.27 1.05H2.77A1.3 1.3 0 0 1 1.5 9.35Z\" fill=\"currentColor\" opacity=\"0.45\"></path>";
let SVG_STEP_CHECK: const u8[:] = "<path d=\"M5 14L8.5 17.5L19 6.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2.8\"></path>";

enum InboxTab {
    Open,
    Done,
}

enum InboxItemKind {
    Decision,
    Pick,
    Approval,
    Question,
}

enum InboxWireframe {
    StarterCards,
    SampleChart,
    MinimalNote,
}

enum InboxStepState {
    Done,
    WaitingOnYou,
    RunningNow,
    Later,
}

struct InboxOption {
    id: const u8[:], title: const u8[:], summary: const u8[:] = "", recommended: bool = false,
    pros: const u8[:][..6] = [], cons: const u8[:][..6] = [],
    wireframe: InboxWireframe = InboxWireframe.MinimalNote,
}
fn option(id: const u8[:], title: const u8[:]) -> InboxOption { InboxOption {id:id,title:title} }
fn with_summary(o: InboxOption, text: const u8[:]) -> InboxOption { InboxOption {summary:text,..o} }
fn with_recommended(o: InboxOption, flag: bool) -> InboxOption { InboxOption {recommended:flag,..o} }
fn with_tradeoffs(o: InboxOption, pros: const u8[:][..6], cons: const u8[:][..6]) -> InboxOption {
    InboxOption {pros:pros,cons:cons,..o}
}
fn with_wireframe(o: InboxOption, wf: InboxWireframe) -> InboxOption { InboxOption {wireframe:wf,..o} }
struct InboxFact { label: const u8[:], value: const u8[:] }
fn fact(label: const u8[:], value: const u8[:]) -> InboxFact { InboxFact {label:label,value:value} }
enum InboxAnswer { Choice, Approve, Decline }
struct InboxDoneState {
    answer: InboxAnswer = InboxAnswer.Choice, option_id: const u8[:] = "",
    text: u8[..4096] = [], label: const u8[:] = "", at_short: const u8[:] = "just now",
    since_steps: const u8[:][..12] = [], since_files: const u8[:][..12] = [],
}
struct InboxItem {
    id: const u8[:], kind: InboxItemKind, question: const u8[:], context: const u8[:] = "",
    task: const u8[:], at_short: const u8[:] = "now", at_long: const u8[:] = "just now",
    unread: bool = false, app: const u8[:] = "",
    options: InboxOption[..8] = [], facts: InboxFact[..12] = [], suggestions: const u8[:][..12] = [],
    completed: bool = false, done: InboxDoneState = InboxDoneState {}, chosen: const u8[:] = "",
}
fn item_new(id: const u8[:], kind: InboxItemKind, question: const u8[:], task: const u8[:]) -> InboxItem {
    InboxItem {id:id,kind:kind,question:question,task:task}
}
fn default_option_id(it: const InboxItem&) -> const u8[:] {
    for opt in it.options { if opt.recommended { return opt.id; } }
    if it.options.len > 0 {it.options[0].id} else {""}
}
fn chosen_index(it: const InboxItem&) -> i64 {
    let chosen = if it.chosen.len == 0 {it.default_option_id()} else {it.chosen};
    for i in 0..it.options.len { if it.options[i].id == chosen { return i; } }
    -1
}
struct InboxTaskStep { label: const u8[:], state: InboxStepState }
fn step(label: const u8[:], state: InboxStepState) -> InboxTaskStep { InboxTaskStep {label:label,state:state} }
struct InboxTaskInfo {
    name: const u8[:], goal: const u8[:], project: const u8[:], status: const u8[:],
    progress: i64 = 0, total: i64 = 0, started: const u8[:],
    steps: InboxTaskStep[..24] = [], artifacts: const u8[:][..16] = [],
}
struct InboxFolderEntry { name: const u8[:], size: const u8[:], modified: const u8[:], is_folder: bool = false }
enum InboxArtifactBody { Document, Sheet, Code, Folder }
struct Check { label: const u8[:], checked: bool }
struct SheetRow { cells: const u8[:][..12] }
struct InboxArtifact {
    name: const u8[:], updated: const u8[:], body: InboxArtifactBody,
    title: const u8[:] = "", paragraphs: const u8[:][..24] = [], checklist: Check[..24] = [],
    headers: const u8[:][..12] = [], rows: SheetRow[..32] = [],
    language: const u8[:] = "", source: const u8[:] = "", entries: InboxFolderEntry[..32] = [],
}

fn default_inbox_items() -> InboxItem[..32] {
    [
        InboxItem {
            id: "queue",
            kind: InboxItemKind.Decision,
            question: "Which queue should the ingest service use?",
            context: "Events arrive in bursts of up to 20k a minute. The service needs retries, and a way to replay a day of events after a bad deploy.",
            task: "Ingest pipeline",
            at_short: "4m",
            at_long: "4 minutes ago",
            unread: false,
            options: [
                option("kafka", "Kafka")
                    .with_summary("A durable log – replay is built in")
                    .with_recommended(true)
                    .with_tradeoffs(
                        [
                            "Replays any day after a bad deploy",
                            "Takes the bursts with room to spare",
                        ],
                        [
                            "One more cluster to run",
                            "Overkill below a thousand events a minute",
                        ]),
                option("sqs", "SQS")
                    .with_summary("Managed, nothing to operate")
                    .with_tradeoffs(
                        [
                            "Zero broker maintenance or paging",
                            "Absorbs burst spikes automatically",
                        ],
                        [
                            "Replay requires separate S3 archive job",
                            "14-day retention ceiling",
                        ]),
                option("postgres", "Postgres queue")
                    .with_summary("Use the database you already have")
                    .with_tradeoffs(
                        [
                            "Transactional with existing order writes",
                            "Nothing new to provision",
                        ],
                        [
                            "20k/min bursts contend with primary OLTP",
                            "Manual vacuum tuning for day-long replay",
                        ]),
            ],
        },
        InboxItem {
            id: "empty-state",
            kind: InboxItemKind.Pick,
            question: "Which empty state for the dashboard?",
            context: "Shown the first time a client opens their workspace before any events arrive. All three fit the current grid.",
            task: "Client dashboard",
            at_short: "18m",
            at_long: "18 minutes ago",
            unread: true,
            options: [
                option("starter", "Starter steps")
                    .with_summary("Three quick actions to connect their first event source")
                    .with_recommended(true)
                    .with_wireframe(InboxWireframe.StarterCards)
                    .with_tradeoffs(
                        ["Gives new admins an obvious first click"],
                        ["Takes more vertical height on mobile"]),
                option("sample", "Sample chart")
                    .with_summary("Ghost throughput bars with a Connect source action")
                    .with_wireframe(InboxWireframe.SampleChart)
                    .with_tradeoffs(
                        ["Previews how live metrics will read"],
                        ["Can look like real traffic at first glance"]),
                option("quiet", "Quiet note")
                    .with_summary("One short line and a single primary button")
                    .with_wireframe(InboxWireframe.MinimalNote)
                    .with_tradeoffs(
                        ["Calm and quick to scan"],
                        ["Less setup guidance"]),
            ],
        },
        InboxItem {
            id: "weekly-update",
            kind: InboxItemKind.Approval,
            question: "Send the weekly update to Northwind?",
            context: "Pulled milestones from 14 merged PRs and drafted the Friday customer note. Ready to send from your Gmail account.",
            task: "Weekly update",
            at_short: "42m",
            at_long: "42 minutes ago",
            unread: true,
            app: "Gmail",
            facts: [
                fact("To", "maya@northwind.co, eng-leads@northwind.co"),
                fact("Subject", "Northwind × Fieldwork – Week 44 progress"),
                fact(
                    "Highlights",
                    "Ingest schema landed, 20k/min load test passed, staging cutover Monday"),
                fact("From", "alex@fieldwork.co via Gmail"),
            ],
        },
        InboxItem {
            id: "launch-tone",
            kind: InboxItemKind.Question,
            question: "What tone should the launch post have?",
            context: "The draft covers the new ingest pipeline and replay guarantees. Pick a direction or write a note on how it should read.",
            task: "Launch post",
            at_short: "1h",
            at_long: "1 hour ago",
            unread: false,
            suggestions: [
                "Technical & matter-of-fact",
                "Short changelog note",
                "Customer story first",
                "Benchmarks up front",
            ],
        },
        InboxItem {
            id: "old-api",
            kind: InboxItemKind.Decision,
            question: "Keep the old API until March or drop it now?",
            context: "Only two staging tokens still call /v1/events, both owned by internal test suites. Keeping the shim adds one translation hop.",
            task: "API migration",
            at_short: "3h",
            at_long: "3 hours ago",
            unread: false,
            options: [
                option("march", "Keep shim until March 1")
                    .with_summary("Translate /v1 calls at the edge and log remaining callers")
                    .with_recommended(true)
                    .with_tradeoffs(
                        [
                            "Zero breakage for unmigrated scripts",
                            "Deprecation headers warn remaining callers",
                        ],
                        ["Maintains dual schema tests for one quarter"]),
                option("drop-now", "Drop /v1 in this release")
                    .with_summary("Update the two internal suites and remove the adapter")
                    .with_tradeoffs(
                        ["Deletes 1,400 lines of translation code now"],
                        ["Any undocumented caller gets 410 Gone"]),
            ],
        },
        InboxItem {
            id: "schema-format",
            kind: InboxItemKind.Decision,
            question: "Avro or JSON Schema for order events?",
            context: "Producers are TypeScript and Go services; analysts query replays in DuckDB.",
            task: "Ingest pipeline",
            at_short: "5h",
            at_long: "5 hours ago",
            unread: false,
            options: [
                option("json-schema", "JSON Schema (draft 2020-12)"),
                option("avro", "Avro with registry"),
            ],
            completed: true, done: InboxDoneState {
                answer: InboxAnswer.Choice, option_id: "json-schema",
                label: "JSON Schema (draft 2020-12)",
                at_short: "4h ago",
                since_steps: [
                    "Generated Go and TypeScript validators",
                    "Validated 50k historical Northwind payloads",
                ],
                since_files: ["event-schema.json"],
            },
        },
        InboxItem {
            id: "staging-pr",
            kind: InboxItemKind.Approval,
            question: "Open staging PR #479 for webhook retry backoff?",
            context: "Adds jittered exponential backoff and dead-letter tags.",
            task: "API migration",
            at_short: "1d",
            at_long: "Yesterday",
            unread: false,
            app: "GitHub",
            facts: [
                fact("Repo", "fieldwork/ingest-gateway"),
                fact("Branch", "feat/webhook-backoff -> main"),
            ],
            completed: true, done: InboxDoneState {
                answer: InboxAnswer.Approve,
                label: "Approved",
                at_short: "Yesterday",
                since_steps: [
                    "CI test suite passed in 2m 14s",
                    "Deployed to staging environment",
                ],
                since_files: ["staging"],
            },
        },
    ]
}

fn default_inbox_tasks() -> InboxTaskInfo[..16] {
    [
        InboxTaskInfo {
            name: "Ingest pipeline",
            goal: "Take in Northwind's order events and keep a day of them to replay after a bad deploy.",
            project: "Northwind",
            status: "Waiting on you",
            progress: 2, total: 4,
            started: "Mon, Nov 3",
            steps: [
                step("Draft the event schema", InboxStepState.Done),
                step("Load test at 20k a minute", InboxStepState.Done),
                step("Pick a queue", InboxStepState.WaitingOnYou),
                step("Deploy to staging", InboxStepState.Later),
            ],
            artifacts: [
                "ingest-design.md",
                "load-test-results.csv",
                "event-schema.json",
                "staging",
            ],
        },
        InboxTaskInfo {
            name: "Client dashboard",
            goal: "Ship the first-run overview for Northwind workspace admins.",
            project: "Northwind",
            status: "Waiting on you",
            progress: 2, total: 3,
            started: "Tue, Nov 4",
            steps: [
                step("Build metric cards and filters", InboxStepState.Done),
                step("Wire live WebSocket feed", InboxStepState.Done),
                step("Pick empty state variant", InboxStepState.WaitingOnYou),
            ],
            artifacts: ["ingest-design.md", "staging"],
        },
        InboxTaskInfo {
            name: "Weekly update",
            goal: "Compile Friday engineering highlights for Northwind stakeholders.",
            project: "Northwind",
            status: "Waiting on you",
            progress: 3, total: 4,
            started: "Fri, Nov 7",
            steps: [
                step("Collect 14 merged pull requests", InboxStepState.Done),
                step("Summarize load test numbers", InboxStepState.Done),
                step("Draft customer email", InboxStepState.Done),
                step("Approve Gmail send", InboxStepState.WaitingOnYou),
            ],
            artifacts: ["load-test-results.csv"],
        },
        InboxTaskInfo {
            name: "Launch post",
            goal: "Write the public release note for replayable event ingestion.",
            project: "Fieldwork Core",
            status: "Waiting on you",
            progress: 1, total: 3,
            started: "Thu, Nov 6",
            steps: [
                step("Outline architecture and benchmarks", InboxStepState.Done),
                step("Set voice and tone", InboxStepState.WaitingOnYou),
                step("Publish changelog draft", InboxStepState.Later),
            ],
            artifacts: ["ingest-design.md", "load-test-results.csv"],
        },
        InboxTaskInfo {
            name: "API migration",
            goal: "Retire legacy /v1/events endpoints cleanly across staging and production.",
            project: "Fieldwork Core",
            status: "Waiting on you",
            progress: 2, total: 4,
            started: "Mon, Nov 3",
            steps: [
                step("Audit active API tokens", InboxStepState.Done),
                step("Land retry backoff PR #479", InboxStepState.Done),
                step("Decide /v1 sunset date", InboxStepState.WaitingOnYou),
                step("Roll out gateway config", InboxStepState.Later),
            ],
            artifacts: ["event-schema.json", "staging"],
        },
    ]
}

fn default_inbox_artifacts() -> InboxArtifact[..16] {
    [
        InboxArtifact {
            name: "ingest-design.md",
            updated: "Updated 6m ago · Markdown",
            body: InboxArtifactBody.Document,
            title: "Ingest pipeline – queue & replay",
            paragraphs: [
                "Northwind peaks at 20,000 order events per minute during flash sales. Every event must be persisted before acknowledging the webhook.",
                "Keeping a 24-hour replay window lets on-call engineers re-run downstream projections after a schema or pricing fix.",
            ],
            checklist: [
                Check {label:"Validate JSON Schema v2 against 50k payloads",checked:true},
                Check {label:"Benchmark 20k/min sustained burst",checked:true},
                Check {label:"Confirm production queue retention",checked:false},
                Check {label:"Cut over staging traffic",checked:false},
            ],
        },
        InboxArtifact {
            name: "load-test-results.csv",
            updated: "Updated 14m ago · Sheet",
            body: InboxArtifactBody.Sheet,
            headers: [
                "Backend",
                "Burst/min",
                "p99",
                "Replay",
            ],
            rows: [
                SheetRow {cells:["Kafka","25,000","14ms","7 days"]},
                SheetRow {cells:["SQS","20,000","29ms","Via S3"]},
                SheetRow {cells:["Postgres","8,500","92ms","Manual"]},
            ],
        },
        InboxArtifact {
            name: "event-schema.json",
            updated: "Updated 1h ago · JSON",
            body: InboxArtifactBody.Code,
            language: "json",
            source: "{\n  \"$schema\": \"https://json-schema.org/draft/2020-12/schema\",\n  \"title\": \"OrderEvent\",\n  \"required\": [\"event_id\", \"tenant\", \"occurred_at\", \"payload\"],\n  \"properties\": {\n    \"event_id\": { \"type\": \"string\" },\n    \"tenant\": { \"type\": \"string\" },\n    \"occurred_at\": { \"type\": \"string\", \"format\": \"date-time\" }\n  }\n}",
        },
        InboxArtifact {
            name: "staging",
            updated: "4 items · Folder",
            body: InboxArtifactBody.Folder,
            entries: [
                InboxFolderEntry {
                    name: "migrations",
                    size: "--",
                    modified: "2h ago",
                    is_folder: true,
                },
                InboxFolderEntry {
                    name: "docker-compose.yml",
                    size: "3.4 KB",
                    modified: "22m ago",
                    is_folder: false,
                },
                InboxFolderEntry {
                    name: "replay-worker.toml",
                    size: "1.8 KB",
                    modified: "11m ago",
                    is_folder: false,
                },
                InboxFolderEntry {
                    name: "smoke-report.txt",
                    size: "6.1 KB",
                    modified: "5m ago",
                    is_folder: false,
                },
            ],
        },
    ]
}


enum AgentInboxEvent { Navigate, Select, Decide, Later, Reopen, OpenArtifact, ArtifactChanged }
struct Event {
    kind: AgentInboxEvent, target: const u8[:], task: const u8[:] = "",
}
enum Pane { Task, Artifact, NewTab }
struct PanelTab { kind: Pane = Pane.Task, name: const u8[:] = "" }
struct AgentInboxScreen {
    id_str: const u8[:] = "inbox",
    shell: kui::AppShell = kui::AppShell { id_str:"inbox-shell",preset:kui::AppShellPreset.Agent,
        active_nav:1,sidebar_width:272.0,panel_width:356.0,side_cards:false },
    workspace: const u8[:] = "Fieldwork", user_name: const u8[:] = "Alex Morgan", email: const u8[:] = "alex@fieldwork.co",
    standalone: bool = false, loading: bool = false, empty: bool = false, running: i64 = 3,
    records: InboxItem[..32] = [], tasks: InboxTaskInfo[..16] = [], artifacts: InboxArtifact[..16] = [],
    tab: InboxTab = InboxTab.Open, selected: const u8[:] = "", reading: bool = false,
    panels: PanelTab[..20] = [PanelTab {}], active_panel: i64 = 0,
    sheet_r: i64 = 0, sheet_c: i64 = 0, sort_ascending: bool = true,
    quick_look: const u8[:] = "", bold: bool = false, italic: bool = false, code: bool = false,
    last_sent: const u8[:] = "", announcement: u8[..8192] = [], toast: u8[..8192] = [],
    timer: kui::ProToastTimer = kui::ProToastTimer {},
    reply: kui::Field = kui::Field {height:32.0},
    answer: kui::Field = kui::Field {mode:kui::InputMode.Multi,height:88.0},
    search: kui::Field = kui::Field {mode:kui::InputMode.Search,height:28.0},
    epoch: f64 = -1.0, events: Event[..32] = [],
}
fn new(id: const u8[:] = "inbox") -> AgentInboxScreen {
    AgentInboxScreen {id_str:id,records:default_inbox_items(),tasks:default_inbox_tasks(),artifacts:default_inbox_artifacts(),
        selected:"queue",panels:[PanelTab {},PanelTab {kind:Pane.Artifact,name:"ingest-design.md"},PanelTab {kind:Pane.Artifact,name:"load-test-results.csv"}]}
}
fn with_standalone(s: AgentInboxScreen, flag: bool) -> AgentInboxScreen { AgentInboxScreen {standalone:flag,..s} }
fn with_workspace(s: AgentInboxScreen, name: const u8[:]) -> AgentInboxScreen { AgentInboxScreen {workspace:name,..s} }
fn with_user(s: AgentInboxScreen, name: const u8[:], email: const u8[:]) -> AgentInboxScreen { AgentInboxScreen {user_name:name,email:email,..s} }
fn with_tasks(s: AgentInboxScreen, tasks: InboxTaskInfo[..16]) -> AgentInboxScreen { AgentInboxScreen {tasks:tasks,..s} }
fn with_artifacts(s: AgentInboxScreen, artifacts: InboxArtifact[..16]) -> AgentInboxScreen { AgentInboxScreen {artifacts:artifacts,..s} }
fn with_open_artifacts(s: AgentInboxScreen, names: const u8[:][..16]) -> AgentInboxScreen {
    var tabs: PanelTab[..20] = [PanelTab {}];
    for name in names { tabs.push(PanelTab {kind:Pane.Artifact,name:name}); }
    AgentInboxScreen {panels:tabs,active_panel:0,..s}
}
fn with_running(s: AgentInboxScreen, n: i64) -> AgentInboxScreen { AgentInboxScreen {running:max(0,n),..s} }
fn with_loading(s: AgentInboxScreen, flag: bool) -> AgentInboxScreen { AgentInboxScreen {loading:flag,..s} }
fn with_empty(s: AgentInboxScreen, flag: bool) -> AgentInboxScreen { AgentInboxScreen {empty:flag,..s} }
fn set_loading(s: AgentInboxScreen&, flag: bool) { s.loading = flag; }
fn set_empty(s: AgentInboxScreen&, flag: bool) { s.empty = flag; }
fn items(s: const AgentInboxScreen&) -> const InboxItem[:] { s.records[..] }
fn selected_id(s: const AgentInboxScreen&) -> const u8[:] { s.selected }
fn status_announcement(s: const AgentInboxScreen&) -> const u8[:] { s.announcement[..] }
fn visible_item_indices(items: const InboxItem[:], tab: InboxTab) -> i64[..32] {
    var out: i64[..32] = [];
    for i in 0..items.len { if items[i].completed == (tab == InboxTab.Done) { out.push(i); } }
    out
}
fn open_count(s: const AgentInboxScreen&) -> i64 { visible_item_indices(s.records,InboxTab.Open).len }
fn done_count(s: const AgentInboxScreen&) -> i64 { s.records.len-s.open_count() }
fn index_of(s: const AgentInboxScreen&, id: const u8[:]) -> i64 {
    for i in 0..s.records.len { if s.records[i].id == id { return i; } }
    -1
}
fn with_items(s: AgentInboxScreen, items: InboxItem[..32]) -> AgentInboxScreen {
    let visible = visible_item_indices(items,InboxTab.Open);
    let selected = if visible.len > 0 {items[visible[0]].id} else if items.len > 0 {items[0].id} else {""};
    AgentInboxScreen {records:items,selected:selected,last_sent:"",..s}
}
fn with_tab(s: AgentInboxScreen, tab: InboxTab) -> AgentInboxScreen {
    let ids = visible_item_indices(s.records,tab);
    AgentInboxScreen {tab:tab,selected:if ids.len == 0 {""} else {s.records[ids[0]].id},..s}
}
fn with_selected(s: AgentInboxScreen, id: const u8[:]) -> AgentInboxScreen {
    let idx = s.index_of(id);
    if idx < 0 { return s; }
    AgentInboxScreen {tab:if s.records[idx].completed {InboxTab.Done} else {InboxTab.Open},selected:id,reading:true,..s}
}
fn current(s: const AgentInboxScreen&) -> i64 {
    let visible = visible_item_indices(s.records,s.tab);
    for i in visible { if s.records[i].id == s.selected { return i; } }
    if visible.len == 0 {-1} else {visible[0]}
}
fn current_task(s: const AgentInboxScreen&) -> i64 {
    if s.empty || s.records.len == 0 || s.tasks.len == 0 { return -1; }
    let name = s.records[max(0,s.current())].task;
    for i in 0..s.tasks.len { if s.tasks[i].name == name { return i; } }
    0
}
fn emit(s: AgentInboxScreen&, kind: AgentInboxEvent, target: const u8[:], task: const u8[:] = "") {
    if s.events.len < 32 { s.events.push(Event {kind:kind,target:target,task:task}); }
}
fn notify(s: AgentInboxScreen&, message: const u8[:], announcement: const u8[:]) {
    s.toast.resize(0);
    s.announcement.resize(0);
    append_label(s.toast,message);
    append_label(s.announcement,announcement);
    s.timer = kui::ProToastTimer {started:kui_ui::now_secs()};
}
fn append_label(out: u8[..8192]&, value: const u8[:]) {
    var size = min(value.len,8192-out.len);
    while size > 0 && size < value.len && (value[size]&0xc0) == 0x80 { size -= 1; }
    out.append(value[..size]);
}
fn done_label(it: const InboxItem&) -> u8[>..] {
    let done = it.done;
    if done.label.len > 0 { return str(done.label); }
    if done.answer == InboxAnswer.Approve { return str("Approved"); }
    if done.answer == InboxAnswer.Decline { return str("Declined"); }
    for opt in it.options {
        if opt.id == done.option_id {
            if done.text.len > 0 { return str(opt.title," — ",done.text); }
            return str(opt.title);
        }
    }
    if done.text.len > 0 { return str(done.text); }
    str("Answered")
}
fn reset_fields(s: AgentInboxScreen&) {
    s.reply.set_value("");
    s.answer.set_value("");
}
fn switch_tab(s: AgentInboxScreen&, t: InboxTab) {
    s.tab = t;
    let ids = visible_item_indices(s.records,t);
    s.selected = if ids.len == 0 {""} else {s.records[ids[0]].id};
}
fn select_item(s: AgentInboxScreen&, i: i64, open_mobile: bool) {
    if i < 0 || i >= s.records.len { return; }
    s.records[i].unread = false;
    s.selected = s.records[i].id;
    s.reading = open_mobile;
    s.reset_fields();
    var has_task = false;
    for p in s.panels { if p.kind == Pane.Task { has_task = true; } }
    if !has_task {
        if s.panels.len < 20 { s.panels.push(PanelTab {}); }
        var j = s.panels.len-1;
        while j > 0 { s.panels[j] = s.panels[j-1]; j -= 1; }
        s.panels[0] = PanelTab {};
    }
    s.active_panel = 0;
    s.emit(AgentInboxEvent.Select,s.selected);
}
fn step_selection(s: AgentInboxScreen&, delta: i64) {
    let ids = visible_item_indices(s.records,s.tab);
    if ids.len == 0 { return; }
    var i: i64 = 0;
    for j in 0..ids.len { if s.records[ids[j]].id == s.selected { i = j; break; } }
    s.select_item(ids[min(ids.len-1,max(0,i+delta))],s.reading);
}
fn choose(s: AgentInboxScreen&, option_idx: i64) {
    let i = s.current();
    if i < 0 || s.tab == InboxTab.Done || option_idx < 0 || option_idx >= s.records[i].options.len { return; }
    s.records[i].chosen = s.records[i].options[option_idx].id;
}
fn submit_current(s: AgentInboxScreen&, ui: kui_ui::Ui&, explicit: InboxAnswer = InboxAnswer.Choice) -> bool {
    if s.tab != InboxTab.Open || s.loading || s.empty { return false; }
    let i = s.index_of(s.selected);
    if i < 0 || s.records[i].completed { return false; }
    let before = visible_item_indices(s.records,s.tab);
    var pos: i64 = 0;
    for j in 0..before.len { if before[j] == i { pos = j; break; } }
    let it .= s.records[i];
    var result = InboxDoneState {since_steps:["Queued orchestrator continuation"]};
    let text = trim(if it.kind == InboxItemKind.Question {s.answer.value()} else {s.reply.value()});
    if it.kind == InboxItemKind.Question && text.len == 0 { return false; }
    if it.kind == InboxItemKind.Approval && (explicit != InboxAnswer.Choice || text.len == 0) {
        result.answer = if explicit == InboxAnswer.Decline {InboxAnswer.Decline} else {InboxAnswer.Approve};
    } else {
        if it.kind == InboxItemKind.Decision || it.kind == InboxItemKind.Pick {
            let idx = it.chosen_index();
            if idx >= 0 { result.option_id = it.options[idx].id; }
        }
        result.text.append(text);
    }
    it.done = result;
    it.unread = false;
    it.completed = true;
    s.last_sent = it.id;
    let after = visible_item_indices(s.records,s.tab);
    s.selected = "";
    if after.len > 0 {
        let next = after[min(pos,after.len-1)];
        s.selected = s.records[next].id;
        s.records[next].unread = false;
    }
    s.notify(str(kui::tr(ui,"Sent","已发送")," · ",it.done_label()),str("Sent. ",after.len," left."));
    s.reset_fields();
    ui.set_focus(kui_ui::eid_hash(s.id_str),true);
    s.emit(AgentInboxEvent.Decide,it.id);
    s.emit(AgentInboxEvent.Select,s.selected);
    true
}
fn later(s: AgentInboxScreen&, ui: kui_ui::Ui&) {
    if s.tab != InboxTab.Open || s.loading || s.empty { return; }
    let i = s.index_of(s.selected);
    if i < 0 || s.records[i].completed { return; }
    let item = s.records[i];
    for j in i+1..s.records.len { s.records[j-1] = s.records[j]; }
    s.records[s.records.len-1] = item;
    s.records[s.records.len-1].unread = false;
    s.switch_tab(InboxTab.Open);
    let next = s.current();
    if next < 0 { return; }
    s.records[next].unread = false;
    s.notify(kui::tr(ui,"Saved for later","已移至稍后处理"),str("Later. Next: ",s.records[next].question));
    s.reply.set_value("");
    s.emit(AgentInboxEvent.Later,item.id);
    s.emit(AgentInboxEvent.Select,s.selected);
}
fn reopen(s: AgentInboxScreen&, id: const u8[:], ui: kui_ui::Ui&) {
    let i = s.index_of(id);
    if i < 0 || !s.records[i].completed { return; }
    let item = s.records[i];
    var j = i;
    while j > 0 { s.records[j] = s.records[j-1]; j -= 1; }
    s.records[0] = item;
    s.records[0].done = InboxDoneState {};
    s.records[0].completed = false;
    s.tab = InboxTab.Open;
    s.selected = item.id;
    s.last_sent = "";
    s.notify(kui::tr(ui,"Reopened in inbox","已重新放回收件箱"),str("Reopened. ",s.open_count()," open."));
    s.emit(AgentInboxEvent.Reopen,item.id);
    s.emit(AgentInboxEvent.Select,item.id);
}
fn open_artifact(s: AgentInboxScreen&, name: const u8[:]) {
    let task = s.current_task();
    let title = if task >= 0 {s.tasks[task].name} else {"Ingest pipeline"};
    var found: i64 = -1;
    for j in 0..s.panels.len {
        if s.panels[j].kind == Pane.Artifact && s.panels[j].name == name { found = j; break; }
    }
    let t = PanelTab {kind:Pane.Artifact,name:name};
    if found >= 0 { s.active_panel = found; }
    else if s.panels[s.active_panel].kind == Pane.NewTab { s.panels[s.active_panel] = t; }
    else if s.panels.len < 20 { s.panels.push(t); s.active_panel = s.panels.len-1; }
    else { return; }
    s.shell.panel_open = true;
    s.emit(AgentInboxEvent.OpenArtifact,name,title);
}
fn close_tab(s: AgentInboxScreen&, i: i64) {
    if i < 0 || i >= s.panels.len { return; }
    for j in i+1..s.panels.len { s.panels[j-1] = s.panels[j]; }
    s.panels.resize(s.panels.len-1);
    if s.panels.len == 0 { s.panels.push(PanelTab {}); s.shell.panel_open = false; }
    s.active_panel = min(s.active_panel,s.panels.len-1);
}

fn action(base: u64, text: const u8[:]) -> u64 { kui_ui::eid_child(base,text) }
fn hit(ui: const kui_ui::Ui&, base: u64, text: const u8[:]) -> bool { ui.was_clicked(action(base,text)) }
fn row_id(base: u64, id: const u8[:]) -> u64 { action(action(base,"row"),id) }
fn opt_id(base: u64, item: const u8[:], id: const u8[:]) -> u64 { action(action(action(base,"opt"),item),id) }
fn artifact_index(s: const AgentInboxScreen&) -> i64 {
    let tab = s.panels[s.active_panel];
    if tab.kind != Pane.Artifact { return -1; }
    for i in 0..s.artifacts.len { if s.artifacts[i].name == tab.name { return i; } }
    -1
}
fn panel_input(s: AgentInboxScreen&, ui: kui_ui::Ui&, base: u64) -> bool {
    if hit(ui,base,"new-tab") {
        if s.panels.len < 20 { s.panels.push(PanelTab {kind:Pane.NewTab}); s.active_panel = s.panels.len-1; }
        return true;
    }
    for i in 0..s.panels.len {
        if ui.was_clicked(kui_ui::eid_index(base,100+i)) { s.active_panel = i; return true; }
        if ui.was_clicked(kui_ui::eid_index(base,150+i)) { s.close_tab(i); return true; }
    }
    for a in s.artifacts {
        if hit(ui,action(base,"file"),a.name) || hit(ui,action(base,"done-file"),a.name) {
            s.open_artifact(a.name);
            return true;
        }
    }
    let i = s.artifact_index();
    if i < 0 { return false; }
    let a .= s.artifacts[i];
    if hit(ui,base,"bold") { s.bold = !s.bold; return true; }
    if hit(ui,base,"italic") { s.italic = !s.italic; return true; }
    if hit(ui,base,"code") { s.code = !s.code; return true; }
    if hit(ui,base,"sort") { s.sort_ascending = !s.sort_ascending; return true; }
    if hit(ui,base,"ql-close") { s.quick_look = ""; return true; }
    let key = action(action(base,"artifact"),a.name);
    for j in 0..a.checklist.len {
        if ui.was_clicked(kui_ui::eid_index(key,j)) {
            a.checklist[j].checked = !a.checklist[j].checked;
            s.emit(AgentInboxEvent.ArtifactChanged,a.name);
            return true;
        }
    }
    for r in 0..a.rows.len {
        for c in 0..a.rows[r].cells.len {
            if ui.was_clicked(kui_ui::eid_index(key,100+r*12+c)) {
                s.sheet_r = r;
                s.sheet_c = c;
                return true;
            }
        }
    }
    for entry in a.entries {
        if hit(ui,key,entry.name) {
            s.quick_look = if s.quick_look == entry.name {""} else {entry.name};
            return true;
        }
    }
    false
}
fn editor_id(f: const kui::Field&) -> u64 { action(f.id,"editor") }
fn field_input(f: kui::Field&, ui: kui_ui::Ui&, width: f32) -> bool {
    var ed = kgpui::Editor {..};
    var layout = kgpui::TextLayout {..};
    f.field_edit(ui,ed,layout,max(1.0,width)) == kui::FieldEvent.Submitted
}
fn update(s: AgentInboxScreen&, ui: kui_ui::Ui&, base: u64, narrow: bool, width: f32) {
    if s.shell.cmd_open || s.shell.mobile_side_open || s.shell.ws_menu_open || s.shell.user_menu_open {
        if ui.key_pressed_named("Escape") {
            s.shell.cmd_open = false;
            s.shell.ws_menu_open = false;
            s.shell.user_menu_open = false;
        }
        return;
    }
    if hit(ui,base,"back") { s.reading = false; ui.set_focus(base); return; }
    if hit(ui,base,"tab-open") { s.switch_tab(InboxTab.Open); ui.set_focus(base); return; }
    if hit(ui,base,"tab-done") { s.switch_tab(InboxTab.Done); ui.set_focus(base); return; }
    if hit(ui,base,"tasks") { s.emit(AgentInboxEvent.Navigate,"Tasks"); return; }
    if hit(ui,base,"thread") { s.emit(AgentInboxEvent.Navigate,"Thread"); return; }
    if s.loading || s.empty { return; }
    if s.panel_input(ui,base) { return; }
    let current = s.current();
    if hit(ui,base,"undo") { s.reopen(s.last_sent,ui); return; }
    if hit(ui,base,"reopen") && current >= 0 { s.reopen(s.records[current].id,ui); return; }
    if hit(ui,base,"later") { s.later(ui); return; }
    if hit(ui,base,"decline") { let _ = s.submit_current(ui,InboxAnswer.Decline); return; }
    if hit(ui,base,"send") { let _ = s.submit_current(ui); return; }
    for i in 0..s.records.len {
        let id = s.records[i].id;
        if hit(ui,action(base,"decided"),id) { s.tab = InboxTab.Done; s.select_item(i,true); return; }
        if ui.was_clicked(row_id(base,id)) { s.select_item(i,true); ui.set_focus(base); return; }
    }
    if current >= 0 && s.tab == InboxTab.Open {
        let it .= s.records[current];
        for j in 0..it.options.len {
            if ui.was_clicked(opt_id(base,it.id,it.options[j].id)) { s.choose(j); ui.set_focus(base); return; }
        }
        for j in 0..it.suggestions.len {
            if ui.was_clicked(kui_ui::eid_index(base,200+j)) { s.answer.set_value(it.suggestions[j]); return; }
        }
    }
    let file = s.artifact_index();
    let folder = file >= 0 && s.artifacts[file].body == InboxArtifactBody.Folder && !s.standalone && ui.viewport_w >= 860.0 && s.shell.panel_open;
    if folder {
        let _ = field_input(s.search,ui,s.shell.panel_width-100.0);
        if ui.is_focused(editor_id(s.search)) {
            if ui.key_pressed_named("Escape") { ui.set_focus(base,true); }
            return;
        }
    }
    if current >= 0 && s.tab == InboxTab.Open && (!narrow || s.reading) {
        let kind = s.records[current].kind;
        let question = kind == InboxItemKind.Question;
        let can_decline = kind == InboxItemKind.Approval && trim(s.reply.value()).len == 0;
        let extra: f32 = if narrow || question {0.0} else if can_decline {213.0} else {114.0};
        let id = if question {editor_id(s.answer)} else {editor_id(s.reply)};
        if ui.is_focused(id) && ui.key_pressed_named("Escape") { ui.set_focus(base,true); return; }
        if question && ui.is_focused(id) {
            for ev in ui.events {
                if ev.kind == kui_ui::UiEventKind.KeyDown && !ev.shift && !ev.ctrl && !ev.meta {
                    let k = ui.event_key_name(ev);
                    if k == "Return" || k == "Enter" { let _ = s.submit_current(ui); return; }
                }
            }
        }
        let submitted = if question {field_input(s.answer,ui,width-26.0)} else {field_input(s.reply,ui,width-26.0-extra)};
        if submitted { let _ = s.submit_current(ui); return; }
        if ui.is_focused(id) { return; }
    }
    var committed = false;
    for ev in ui.events { if ev.kind == kui_ui::UiEventKind.TextInput { committed = true; } }
    for ev in ui.events {
        if ev.ctrl || ev.meta || ev.alt { continue; }
        if committed && ev.kind == kui_ui::UiEventKind.KeyDown && ui.event_key_name(ev).len == 1 { continue; }
        if ev.kind != kui_ui::UiEventKind.KeyDown && ev.kind != kui_ui::UiEventKind.TextInput { continue; }
        let k = ui.event_key_name(ev);
        // SDL also sends committed text. Use its KeyDown for navigation and TextInput for printable keys.
        let ch = if k.len == 1 {k[0] as u32} else {ev.codepoint};
        if ch == 106 || ch == 74 || k == "Down" { s.step_selection(1); ui.set_focus(base,true); }
        else if ch == 107 || ch == 75 || k == "Up" { s.step_selection(-1); ui.set_focus(base,true); }
        else if k == "Home" { s.step_selection(-32); ui.set_focus(base,true); }
        else if k == "End" { s.step_selection(32); ui.set_focus(base,true); }
        else if k == "Left" && s.tab != InboxTab.Open { s.switch_tab(InboxTab.Open); ui.set_focus(base,true); }
        else if k == "Right" && s.tab != InboxTab.Done { s.switch_tab(InboxTab.Done); ui.set_focus(base,true); }
        else if ch >= 49 && ch <= 51 { s.choose(ch-49); ui.set_focus(base,true); }
        else if k == "Return" || k == "Enter" { let _ = s.submit_current(ui); }
        else if ch == 97 || ch == 65 || ch == 100 || ch == 68 {
            let i = s.current();
            if i >= 0 && s.records[i].kind == InboxItemKind.Approval {
                let _ = s.submit_current(ui,if ch == 97 || ch == 65 {InboxAnswer.Approve} else {InboxAnswer.Decline});
            }
        } else if ch == 108 || ch == 76 { s.later(ui); }
        else if ch == 114 || ch == 82 || ch == 47 {
            let i = s.current();
            if i >= 0 && s.tab == InboxTab.Open {
                if narrow { s.reading = true; }
                ui.set_focus(if s.records[i].kind == InboxItemKind.Question {editor_id(s.answer)} else {editor_id(s.reply)},true);
            }
        } else if ch == 117 || ch == 85 {
            if s.last_sent.len > 0 { s.reopen(s.last_sent,ui); }
            else if s.tab == InboxTab.Done && s.current() >= 0 { s.reopen(s.records[s.current()].id,ui); }
        } else if k == "Escape" {
            if s.quick_look.len > 0 { s.quick_look = ""; }
            else { s.reading = false; }
        }
    }
}
fn render_kind_glyph(ui: kui_ui::Ui&, kind: InboxItemKind, is_done: bool, is_declined: bool, sz: f32, p: kui::ProPalette) -> kui_ui::El {
    if is_done {
        if is_declined {
            return kui_ui::svg_el(ui, SVG_DECLINED, sz, 24.0, p.muted);
        }
        return kui_ui::svg_el(ui, SVG_APPROVAL, sz, 24.0, p.green);
    }
    match kind {
        Decision => kui_ui::svg_el(ui, SVG_DECISION, sz, 24.0, p.purple),
        Pick => kui_ui::svg_el(ui, SVG_PICK, sz, 24.0, p.blue),
        Approval => kui_ui::svg_el(ui, SVG_APPROVAL, sz, 24.0, p.green),
        Question => kui_ui::svg_el(ui, SVG_QUESTION, sz, 24.0, p.orange),
    }
}

fn render_wireframe(ui: kui_ui::Ui&, wf: InboxWireframe, p: kui::ProPalette) -> kui_ui::El {
    let ink = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.50) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.42) };
    let mid = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.20) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.16) };
    let soft = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.07) };

    let inner = match wf {
        StarterCards => {
            var cards = kui_ui::div(ui).w_full().flex_row().gap(5.0);
            for _ in 0..3 {
                cards = cards.child(
                    kui_ui::div(ui).flex_1().h(34.0).rounded(3.5).bg(soft).p(5.0).flex_col().justify_between()
                        .child(kui_ui::div(ui).size(7.0).rounded(1.5).bg(mid))
                        .child(kui_ui::div(ui).w_full().h(3.0).rounded(1.5).bg(ink))
                );
            }
            kui_ui::div(ui).size_full().p(10.0).flex_col().justify_between()
                .child(
                    kui_ui::div(ui).flex_col().gap(4.0)
                        .child(kui_ui::div(ui).w(52.0).h(5.0).rounded(2.0).bg(ink))
                        .child(kui_ui::div(ui).w(78.0).h(3.5).rounded(1.5).bg(mid))
                )
                .child(cards)
        },
        SampleChart => {
            let hs: f32[7] = [14.0,22.0,18.0,30.0,25.0,36.0,28.0];
            var bars = kui_ui::div(ui).w_full().h(40.0).flex_row().items_end().gap(4.0);
            for i in 0..7 {
                bars = bars.child(kui_ui::div(ui).flex_1().h(hs[i]).rounded(1.5).bg(if hs[i] > 28.0 { mid } else { soft }));
            }
            kui_ui::div(ui).size_full().p(10.0).flex_col().justify_between()
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                        .child(kui_ui::div(ui).w(44.0).h(5.0).rounded(2.0).bg(ink))
                        .child(kui_ui::div(ui).w(26.0).h(9.0).rounded(2.5).bg(mid))
                )
                .child(bars)
        },
        MinimalNote => {
            kui_ui::div(ui).size_full().p(10.0).flex_col().items_center().justify_center().gap(5.0)
                .child(kui_ui::div(ui).size(14.0).rounded(3.0).bg(soft))
                .child(kui_ui::div(ui).w(64.0).h(4.5).rounded(2.0).bg(ink))
                .child(kui_ui::div(ui).w(82.0).h(3.5).rounded(1.5).bg(mid))
                .child(kui_ui::div(ui).mt(2.0).w(38.0).h(10.0).rounded(2.5).bg(ink))
        },
    };

    kui_ui::div(ui).w_full().h(84.0).rounded(6.0).bg(p.card).border_1().border_color(p.line).overflow_hidden().child(inner)
}

fn label(ui: kui_ui::Ui&, text: const u8[:], size: f32, color: kgpui::Hsla, h: f32 = 18.0) -> kui_ui::El {
    kui_ui::text_el(ui,text).text_size(size).line_height(h).h(h).text_color(color).whitespace_nowrap()
}
fn button(ui: kui_ui::Ui&, id: u64, name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).id_u64(id).role(kgpui::Role.Button).tab_index(0).aria_label(name).focus_ring(p.focus)
        .cursor_pointer().rounded(8.0).hover_bg(p.hover).flex_none().flex_row().items_center().justify_center()
}
fn command(ui: kui_ui::Ui&, id: u64, name: const u8[:], style: kui::ProBtnStyle, icon: kui::ProIcon = kui::ProIcon.Check) -> kui_ui::El {
    let p = kui::pro_palette();
    let primary = style == kui::ProBtnStyle.Primary;
    let ink = if primary {p.on_primary} else if style == kui::ProBtnStyle.Ghost {p.muted} else {p.ink};
    var b = button(ui,id,name).h(28.0).px_pad(9.0).gap(5.0);
    if primary { b = b.bg(p.primary).hover_bg(p.primary.opacity(0.85)); }
    if style == kui::ProBtnStyle.Secondary { b = b.bg(p.card).border_1().border_color(p.line_strong); }
    if icon != kui::ProIcon.Check { b = b.child(kui::pro_icon(ui,icon,13.0,ink)); }
    b.child(label(ui,name,12.5,ink).font_medium())
}
fn file_icon(ui: kui_ui::Ui&, name: const u8[:], size: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    if !kui::contains_ci(name,".") { return kui_ui::svg_el(ui,SVG_FILE_FOLDER,size,12.0,p.amber); }
    if ends_with(name,".csv") || ends_with(name,".xlsx") { return kui_ui::svg_el(ui,SVG_FILE_SHEET,size,12.0,p.green); }
    if ends_with(name,".json") || ends_with(name,".ts") || ends_with(name,".rs") || ends_with(name,".sql") {
        return kui_ui::svg_el(ui,SVG_FILE_CODE,size,12.0,p.orange);
    }
    kui_ui::svg_el(ui,SVG_FILE_DOC,size,12.0,p.blue)
}
fn file_button(ui: kui_ui::Ui&, base: u64, name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    button(ui,action(base,name),name).h(26.0).pl(7.0).pr(9.0).gap(6.0).bg(p.chip).hover_bg(p.chip_hover)
        .child(file_icon(ui,name,12.0)).child(label(ui,name,12.0,p.ink))
}
fn field_view(f: kui::Field&, ui: kui_ui::Ui&, width: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    var ed = kgpui::Editor {..};
    var layout = kgpui::TextLayout {..};
    kui::restore_buffer(f.editor,ed);
    let multi = f.mode == kui::InputMode.Multi;
    let search = f.mode == kui::InputMode.Search;
    let w = max(1.0,width-(if search {40.0} else {26.0}));
    kui::field_shape(layout,ed,multi,w,false);
    f.editor.focused = ui.is_focused(editor_id(f));
    var box = kui_ui::div(ui).id_u64(action(f.id,"shell")).w(width).h(f.height).flex_none().px_pad(12.0)
        .border_1().border_color(if f.editor.focused {p.line_strong} else {p.line}).bg(p.card).rounded(8.0)
        .cursor_text().flex_row().items_center();
    if multi { box = box.py_pad(10.0); }
    if search { box = box.px_pad(9.0).gap(6.0).child(kui::pro_icon(ui,kui::ProIcon.Search,14.0,p.faint)); }
    box.child(f.field_text(ui,ed,layout,w,ui.reduced_motion))
}
fn skeleton(ui: kui_ui::Ui&, width: f32, height: f32, color: kgpui::Hsla) -> kui_ui::El {
    kui::pro_skeleton_bar(ui,width,height).flex_none().bg(color)
}
fn list_column(s: const AgentInboxScreen&, ui: kui_ui::Ui&, base: u64, narrow: bool, width: f32, shade: kgpui::Hsla) -> kui_ui::El {
    let p = kui::pro_palette();
    let opened = s.tab == InboxTab.Open;
    let sid = action(base,"inbox-tabs");
    let open_id = action(base,"tab-open");
    let done_id = action(base,"tab-done");
    var segment = kui_ui::div(ui).id_u64(sid).relative().flex_row().gap(2.0).items_center().h(28.0)
        .child(kui::pro_pill_indicator(ui,sid,if opened {open_id} else {done_id},8.0,p.chip,p.line.opacity(0.0),false));
    for i in 0..2 {
        let name = if i == 0 {kui::tr(ui,"Open","待处理")} else {kui::tr(ui,"Done","已完成")};
        let on = opened == (i == 0);
        segment = segment.child(button(ui,if i == 0 {open_id} else {done_id},name).h(28.0).px_pad(8.0)
            .role(kgpui::Role.Tab).selected(on).hover_bg(if on {p.chip} else {p.hover})
            .child(label(ui,name,13.0,if on {p.ink} else {p.muted})));
    }
    let n = s.open_count();
    var title = kui_ui::div(ui).flex_row().items_center().gap(7.0)
        .child(label(ui,kui::tr(ui,"Inbox","收件箱"),13.0,p.ink).font_medium());
    if n > 0 && !s.loading && !s.empty { title = title.child(label(ui,str(n),13.0,p.faint)); }
    // Leave room for the compact shell's sidebar button.
    let menu = ui.viewport_w < 680.0 && !s.standalone;
    let header = kui_ui::div(ui).h(48.0).w_full().flex_none().pl(if menu {44.0} else {20.0}).pr(12.0)
        .border_b_1().border_color(p.line).flex_row().items_center().justify_between().gap(8.0).child(title).child(segment);
    let ids = visible_item_indices(s.records,s.tab);
    let selected = s.current();
    var rows = kui_ui::div(ui).w_full().flex_none().flex_col().gap(2.0);
    if s.loading {
        for i in 0..5 {
            rows = rows.child(kui_ui::div(ui).w_full().h(56.0).flex_row().items_center().px_pad(12.0).gap(12.0)
                .child(skeleton(ui,16.0,16.0,shade))
                .child(kui_ui::div(ui).flex_col().gap(6.0).child(skeleton(ui,min(width-90.0,170.0+i*8.0),12.0,shade))
                    .child(skeleton(ui,84.0,10.0,shade))));
        }
    } else if s.empty || ids.len == 0 {
        let note = if s.empty {kui::tr(ui,"No items yet","暂无待办事项")} else if opened {
            kui::tr(ui,"Nothing waiting on you","没有等待你决定的事项")
        } else {kui::tr(ui,"Nothing answered yet","暂无已处理记录")};
        rows = rows.child(label(ui,note,13.0,p.muted).mt(10.0).ml(12.0));
    } else {
        for i in ids {
            let it .= s.records[i];
            let on = !narrow && selected == i;
            let time = if it.completed {it.done.at_short} else {it.at_short};
            let meta = kui_ui::div(ui).w_full().flex_row().items_center().gap(5.0)
                .child(label(ui,it.task,12.0,p.muted,16.0).min_w_0().truncate())
                .child(label(ui,"·",12.0,p.faint,16.0).flex_none()).child(label(ui,time,12.0,p.muted,16.0).flex_none());
            var dot = kui_ui::div(ui).w(6.0).flex_none().pt(7.0);
            if it.unread && !it.completed { dot = dot.child(kui_ui::div(ui).size(6.0).rounded_full().bg(p.blue)); }
            let glyph = render_kind_glyph(ui,it.kind,it.completed,it.done.answer == InboxAnswer.Decline,16.0,p);
            let row = button(ui,row_id(base,it.id),str(it.question,", ",it.task,if it.unread {", unread"} else {", read"}))
                .role(kgpui::Role.ListBoxOption).tab_index(if on {0} else {-1}).selected(on)
                .h(56.0).w_full().px_pad(12.0).py_pad(10.0).gap(12.0).items_start().justify_start()
                .bg(if on {p.chip} else {kgpui::transparent_black()}).hover_bg(if on {p.chip} else {p.hover})
                .child(kui_ui::div(ui).h(20.0).w(16.0).flex_none().flex_row().items_center().child(glyph))
                .child(kui_ui::div(ui).flex_1().min_w_0().flex_col()
                    .child(label(ui,it.question,13.0,p.ink,20.0).w_full().truncate()).child(meta)).child(dot);
            rows = rows.child(row);
        }
    }
    if !s.loading { rows = kui::pro_view_transition(ui,action(base,"list-transition"),if s.empty {2} else if opened {0} else {1},rows).flex_none(); }
    var col = kui_ui::div(ui).w(width).h_full().flex_none().min_h_0().flex_col().child(header);
    if !narrow { col = col.border_r_1().border_color(p.line); }
    col.child(kui_ui::div(ui).id_u64(action(base,"rows-scroll")).role(kgpui::Role.ListBox)
        .flex_1().min_h_0().w_full().flex_col().overflow_y_scroll().pt(6.0).pb(16.0).px_pad(8.0).child(rows))
}

fn box(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).w_full().flex_none().rounded(8.0).bg(p.card).border_1().border_color(p.line)
}
fn number(ui: kui_ui::Ui&, i: i64, selected: bool, size: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    var b = kui_ui::div(ui).size(size).flex_none().flex_row().items_center().justify_center().rounded(5.0);
    if selected { b = b.bg(p.primary); }
    else { b = b.border_1().border_color(p.line_strong); }
    b.child(label(ui,str(i+1),11.0,if selected {p.on_primary} else {p.muted},14.0).font_medium())
}
fn decision(ui: kui_ui::Ui&, base: u64, it: const InboxItem&, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    var group = box(ui).p(4.0).flex_col().gap(2.0);
    let current = it.chosen_index();
    for i in 0..it.options.len {
        let opt = it.options[i];
        let id = opt_id(base,it.id,opt.id);
        let on = i == current;
        var name = kui_ui::div(ui).w_full().h(20.0).flex_none().flex_row().items_center().gap(8.0)
            .child(label(ui,opt.title,13.0,p.ink,20.0).font_medium().min_w_0().truncate());
        if opt.recommended {
            let blue = if p.dark {p.blue} else {kui_ui::rgb(0x006dcb)};
            name = name.child(kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(4.0).bg(p.blue.opacity(0.13)).flex_none()
                .child(label(ui,kui::tr(ui,"Recommended","推荐"),11.0,blue).font_medium()));
        }
        var body = kui_ui::div(ui).flex_1().min_w_0().flex_col().child(name);
        if opt.summary.len > 0 { body = body.child(label(ui,opt.summary,13.0,p.muted,20.0).w_full().truncate()); }
        let count = opt.pros.len+opt.cons.len;
        if count > 0 {
            let t = kui::pro_phase(ui,action(id,"progress"),on,0.24,0.24);
            if on || t > 0.002 {
                var lines = kui_ui::div(ui).w_full().pt(8.0).flex_col().gap(2.0);
                for n in 0..count {
                    let pro = n < opt.pros.len;
                    let text = if pro {opt.pros[n]} else {opt.cons[n-opt.pros.len]};
                    lines = lines.child(kui_ui::div(ui).w_full().flex_row().items_start().gap(8.0)
                        .child(label(ui,if pro {"+"} else {"–"},12.0,p.faint).w(8.0).flex_none().font_medium())
                        .child(kui_ui::paragraph_el(ui,text,max(1.0,w-82.0),12.0,18.0,p.muted)));
                }
                body = body.child(kui::pro_fold(ui,action(id,"tradeoffs"),t,count*20.0+6.0,lines));
            }
        }
        group = group.child(button(ui,id,opt.title).role(kgpui::Role.RadioButton).checked(on)
            .min_h(56.0).w_full().px_pad(12.0).py_pad(10.0).items_start().justify_start().gap(12.0)
            .bg(if on {p.chip} else {kgpui::transparent_black()}).hover_bg(if on {p.chip} else {p.hover})
            .child(number(ui,i,on,20.0)).child(body));
    }
    group
}
fn pick(ui: kui_ui::Ui&, base: u64, it: const InboxItem&, narrow: bool, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let sid = action(action(base,"pick"),it.id);
    let index = it.chosen_index();
    let gap: f32 = if narrow {4.0} else {8.0};
    let cell_w = max(1.0,(w+gap)/max(1,it.options.len)-gap);
    var group = kui_ui::div(ui).w_full().flex_none().flex_col().gap(10.0);
    var grid = kui_ui::div(ui).id_u64(sid).w_full().relative().flex_row().gap(gap);
    if index >= 0 {
        let checked = opt_id(base,it.id,it.options[index].id);
        grid = grid.child(kui::pro_pill_indicator(ui,sid,checked,8.0,p.chip,p.line.opacity(0.0),false));
    }
    for i in 0..it.options.len {
        let opt = it.options[i];
        let on = i == index;
        var bottom = kui_ui::div(ui).w_full().h(20.0).flex_row().items_center().px_pad(2.0).gap(7.0);
        if !narrow { bottom = bottom.child(number(ui,i,on,18.0)); }
        bottom = bottom.child(label(ui,opt.title,13.0,p.ink,20.0).font_medium().min_w_0().truncate());
        grid = grid.child(button(ui,opt_id(base,it.id,opt.id),opt.title).role(kgpui::Role.RadioButton).checked(on)
            .w(cell_w).min_w_0().flex_col().items_stretch().p(6.0).pb(8.0).gap(8.0)
            .child(render_wireframe(ui,opt.wireframe,p)).child(bottom));
    }
    group = group.child(grid);
    if index >= 0 {
        let opt = it.options[index];
        var notes = box(ui).flex_col().px_pad(12.0).py_pad(9.0).gap(3.0);
        if opt.summary.len > 0 { notes = notes.child(kui_ui::paragraph_el(ui,opt.summary,w-26.0,12.5,20.0,p.text)); }
        for line in opt.pros { notes = notes.child(kui_ui::paragraph_el(ui,str("+ ",line),w-26.0,12.0,19.0,p.muted)); }
        for line in opt.cons { notes = notes.child(kui_ui::paragraph_el(ui,str("– ",line),w-26.0,12.0,19.0,p.muted)); }
        group = group.child(kui::pro_view_transition(ui,action(sid,"summary"),index,notes));
    }
    group
}
fn approval(ui: kui_ui::Ui&, it: const InboxItem&, narrow: bool, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let lw: f32 = if narrow {60.0} else {76.0};
    var card = box(ui).px_pad(16.0).py_pad(4.0).flex_col();
    for i in 0..it.facts.len {
        let f = it.facts[i];
        var line = kui_ui::div(ui).w_full().min_h(40.0).flex_row().items_start().gap(12.0).py_pad(8.0);
        if i > 0 { line = line.border_t_1().border_color(p.line); }
        card = card.child(line.child(kui_ui::paragraph_el(ui,f.label,lw,13.0,20.0,p.muted))
            .child(kui_ui::paragraph_el(ui,f.value,max(1.0,w-46.0-lw),13.0,20.0,p.ink)));
    }
    card
}
fn question(s: AgentInboxScreen&, ui: kui_ui::Ui&, base: u64, it: const InboxItem&, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    var body = kui_ui::div(ui).w_full().flex_none().flex_col().gap(12.0);
    if it.suggestions.len > 0 {
        var chips = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
        for i in 0..it.suggestions.len {
            let name = it.suggestions[i];
            let on = trim(s.answer.value()) == name;
            var control = button(ui,kui_ui::eid_index(base,200+i),name).h(28.0).max_w(w).px_pad(10.0).bg(p.chip).hover_bg(p.chip_hover);
            if on { control = control.border_1().border_color(p.line_strong); }
            chips = chips.child(control.child(label(ui,name,13.0,if on {p.ink} else {p.text}).truncate()));
        }
        body = body.child(chips);
    }
    body.child(s.answer.field_view(ui,w))
}
fn footer(s: AgentInboxScreen&, ui: kui_ui::Ui&, base: u64, kind: InboxItemKind, narrow: bool, w: f32) -> kui_ui::El {
    let question = kind == InboxItemKind.Question;
    let approval = kind == InboxItemKind.Approval && trim(s.reply.value()).len == 0;
    let send_label = if approval {kui::tr(ui,"Approve","批准")} else {kui::tr(ui,"Send","发送")};
    let later_label = kui::tr(ui,"Later","稍后");
    let decline_label = kui::tr(ui,"Decline","拒绝");
    let disabled = question && trim(s.answer.value()).len == 0;
    var actions = kui_ui::div(ui).flex_row().items_center().justify_end().flex_none().gap(8.0)
        .child(command(ui,action(base,"later"),later_label,kui::ProBtnStyle.Ghost));
    if approval { actions = actions.child(command(ui,action(base,"decline"),decline_label,kui::ProBtnStyle.Secondary)); }
    actions = actions.child(command(ui,action(base,"send"),send_label,kui::ProBtnStyle.Primary)
        .opacity(if disabled {0.42} else {1.0}).disabled(disabled));
    var row = kui_ui::div(ui).mt(16.0).flex_none().w_full().gap(8.0);
    if question { return row.flex_row().justify_end().child(actions); }
    let buttons = kui_ui::measure_text_width(later_label,12.5,kui_ui::FontFamily.Sans,kui_ui::FontWeight.Medium)
        +kui_ui::measure_text_width(send_label,12.5,kui_ui::FontFamily.Sans,kui_ui::FontWeight.Medium)+52.0
        +(if approval {kui_ui::measure_text_width(decline_label,12.5,kui_ui::FontFamily.Sans,kui_ui::FontWeight.Medium)+28.0} else {0.0});
    let stacked = narrow || w-buttons < 60.0;
    row = if stacked {row.flex_col().items_stretch()} else {row.flex_row().items_center()};
    row.child(s.reply.field_view(ui,if stacked {w} else {w-buttons})).child(actions)
}
fn done_detail(ui: kui_ui::Ui&, base: u64, it: const InboxItem&, body: kui_ui::El, width: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let d = it.done;
    let badge = render_kind_glyph(ui,it.kind,true,d.answer == InboxAnswer.Decline,16.0,p);
    let row = box(ui).mt(24.0).px_pad(14.0).py_pad(10.0).gap(10.0).flex_row().items_center()
        .child(badge.flex_none()).child(label(ui,it.done_label(),13.0,p.ink).font_medium().flex_1().min_w_0().truncate())
        .child(label(ui,d.at_short,12.0,p.muted).flex_none())
        .child(command(ui,action(base,"reopen"),kui::tr(ui,"Reopen","重新打开"),kui::ProBtnStyle.Secondary,kui::ProIcon.Undo));
    var out = body.child(row);
    if d.since_steps.len > 0 || d.since_files.len > 0 {
        var section = kui_ui::div(ui).w_full().mt(20.0).gap(8.0).flex_col()
            .child(label(ui,kui::tr(ui,"Since then","后续进展"),12.0,p.muted).font_medium());
        for text in d.since_steps {
            section = section.child(kui_ui::div(ui).w_full().gap(8.0).flex_row().items_start()
                .child(kui::pro_icon(ui,kui::ProIcon.Check,14.0,p.green).mt(3.0))
                .child(kui_ui::paragraph_el(ui,text,width-22.0,13.0,20.0,p.ink)));
        }
        if d.since_files.len > 0 {
            var files = kui_ui::div(ui).w_full().mt(4.0).flex_row().flex_wrap().gap(6.0);
            for name in d.since_files { files = files.child(file_button(ui,action(base,"done-file"),name)); }
            section = section.child(files);
        }
        out = out.child(section);
    }
    out
}

fn detail(s: AgentInboxScreen&, ui: kui_ui::Ui&, base: u64, i: i64, narrow: bool, width: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let it .= s.records[i];
    let inset: f32 = if narrow {20.0} else {36.0};
    let w = width-2.0*inset;
    var body = kui_ui::div(ui).w(width).flex_none().pt(if narrow {18.0} else {68.0}).pb(64.0).px_pad(inset).flex_col();
    let last = s.index_of(s.last_sent);
    if !it.completed && last >= 0 {
        let text = str(kui::tr(ui,"Sent – it'll take it from here","已发送，智能体将继续执行")," · ",s.records[last].done_label());
        body = body.child(kui_ui::div(ui).w_full().h(34.0).mb(18.0).px_pad(12.0).rounded(8.0).bg(p.chip)
            .flex_none().flex_row().items_center().gap(8.0)
            .child(kui_ui::div(ui).size(18.0).flex_none().rounded_full().bg(p.green_soft).flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui,kui::ProIcon.Check,11.0,p.green)))
            .child(label(ui,text,12.5,p.text).flex_1().min_w_0().truncate())
            .child(command(ui,action(base,"undo"),kui::tr(ui,"Undo","撤销"),kui::ProBtnStyle.Ghost,kui::ProIcon.Undo)));
    }
    var meta = kui_ui::div(ui).w_full().h(16.0).flex_none().flex_row().items_center().gap(7.0)
        .child(render_kind_glyph(ui,it.kind,it.completed,it.done.answer == InboxAnswer.Decline,14.0,p).flex_none());
    if !it.completed && it.app.len > 0 { meta = meta.child(kui::pro_app_tile(ui,it.app,16.0)); }
    meta = meta.child(label(ui,it.task,12.0,p.muted,16.0).min_w_0().truncate())
        .child(label(ui,"·",12.0,p.faint,16.0).flex_none()).child(label(ui,it.at_long,12.0,p.muted,16.0).flex_none());
    body = body.child(meta).child(kui_ui::paragraph_el(ui,it.question,w,if narrow {20.0} else {24.0},
        if narrow {28.0} else {32.0},p.ink,kui_ui::FontWeight.Medium).mt(10.0));
    if it.context.len > 0 {
        var context = kui_ui::paragraph_el(ui,it.context,w,14.0,22.0,p.text).mt(if it.completed {10.0} else {12.0});
        if !it.completed { context = context.max_h(66.0).overflow_hidden(); }
        body = body.child(context);
    }
    if it.completed { return done_detail(ui,base,it,body,w); }
    let content = match it.kind {
        Decision => decision(ui,base,it,w),
        Pick => pick(ui,base,it,narrow,w),
        Approval => approval(ui,it,narrow,w),
        Question => s.question(ui,base,it,w),
    };
    body.child(content.mt(28.0)).child(s.footer(ui,base,it.kind,narrow,w))
}

fn empty_view(s: const AgentInboxScreen&, ui: kui_ui::Ui&, base: u64, narrow: bool, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let height = ui.viewport_h-(if narrow {48.0} else {0.0})-(if s.standalone {0.0} else {18.0});
    var el = kui_ui::div(ui).min_h(height).w_full().flex_none().flex_col().items_center().justify_center().px_pad(24.0);
    if s.empty || s.tab == InboxTab.Done {
        let title = if s.empty {kui::tr(ui,"Nothing in your inbox yet","收件箱中暂无内容")} else {kui::tr(ui,"No answered items yet","暂无已处理记录")};
        let desc = if s.empty {kui::tr(ui,"Decisions, approvals and questions from your agents will appear here.","智能体的决策、审批和问题将显示在这里。")}
            else {kui::tr(ui,"Decisions and approvals you send will appear here so you can review or reopen them.","你提交的决策与审批会保存在此处，方便随时查看或重新打开。")};
        el = el.gap(10.0).child(kui::pro_icon(ui,if s.empty {kui::ProIcon.Inbox} else {kui::ProIcon.Check},24.0,p.muted))
            .child(label(ui,title,15.0,p.ink,24.0).font_medium())
            .child(kui_ui::text_el(ui,desc).w(min(w-48.0,350.0)).text_size(13.0).line_height(20.0).text_center().text_color(p.muted));
        if s.empty { el = el.child(command(ui,action(base,"thread"),kui::tr(ui,"Go to Thread","前往会话"),kui::ProBtnStyle.Primary)); }
        return el;
    }
    let text = if s.running == 1 {str(kui::tr(ui,"1 task keeps running in the background","1 个任务仍在后台运行"))}
        else {str(s.running," ",kui::tr(ui,"tasks keep running in the background","个任务仍在后台运行"))};
    var actions = kui_ui::div(ui).flex_row().gap(8.0).items_center()
        .child(command(ui,action(base,"tasks"),kui::tr(ui,"Open Tasks","查看任务"),kui::ProBtnStyle.Secondary));
    if s.last_sent.len > 0 {
        actions = actions.child(command(ui,action(base,"undo"),kui::tr(ui,"Undo last","撤销上一条"),kui::ProBtnStyle.Ghost,kui::ProIcon.Undo));
    }
    el.child(kui::pro_check_draw(ui,action(base,"caught"),true,36.0,false,p.green))
        .child(label(ui,kui::tr(ui,"You're all caught up","已全部处理完毕"),15.0,p.ink,24.0).font_medium().mt(16.0))
        .child(label(ui,text,13.0,p.muted,20.0).mt(2.0).mb(20.0)).child(actions)
}
fn reading_column(s: AgentInboxScreen&, ui: kui_ui::Ui&, base: u64, narrow: bool, w: f32, shade: kgpui::Hsla) -> kui_ui::El {
    let p = kui::pro_palette();
    var col = kui_ui::div(ui).flex_1().min_w_0().h_full().min_h_0().flex_col();
    if narrow {
        let button = command(ui,action(base,"back"),kui::tr(ui,"Inbox","返回收件箱"),kui::ProBtnStyle.Ghost,kui::ProIcon.ChevronLeft);
        col = col.child(kui_ui::div(ui).h(48.0).w_full().flex_none().pl(if ui.viewport_w < 680.0 && !s.standalone {42.0} else {12.0})
            .border_b_1().border_color(p.line).flex_row().items_center().child(button));
    }
    let i = s.current();
    let limit = max(90.0,min(w,580.0));
    var content = kui_ui::div(ui).w_full().flex_none().flex_col().items_center();
    if s.loading {
        let available = limit-(if narrow {40.0} else {72.0});
        var lines = kui_ui::div(ui).w(available).pt(if narrow {24.0} else {72.0}).pb(56.0).flex_col().gap(12.0)
            .child(skeleton(ui,min(available,148.0),12.0,shade))
            .child(skeleton(ui,available*0.88,26.0,shade)).child(skeleton(ui,available,14.0,shade))
            .child(skeleton(ui,available*0.7,14.0,shade));
        for _ in 0..3 { lines = lines.child(skeleton(ui,available,56.0,shade)); }
        content = content.child(lines);
    } else {
        let key: i64 = if s.empty {-2} else if i < 0 {-1} else {kui_ui::eid_hash(s.records[i].id) as i64};
        if i >= 0 && !s.empty { content = content.child(s.detail(ui,base,i,narrow,limit)); }
        else { content = content.child(s.empty_view(ui,base,narrow,w)); }
        content = kui::pro_view_transition(ui,action(base,"reading-vtx"),if s.tab == InboxTab.Done {-key} else {key},content).flex_none();
    }
    col.child(kui_ui::div(ui).id_u64(action(base,"detail-scroll")).flex_1().min_h_0().w_full().flex_col().overflow_y_scroll().child(content))
}
fn panel_row(ui: kui_ui::Ui&, name: const u8[:], content: kui_ui::El) -> kui_ui::El {
    kui_ui::div(ui).w_full().h(26.0).flex_row().items_center().flex_none()
        .child(label(ui,name,12.0,kui::pro_palette().muted).w(76.0).flex_none()).child(content)
}
fn task_pane(s: const AgentInboxScreen&, ui: kui_ui::Ui&, base: u64, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let index = s.current_task();
    if index < 0 { return label(ui,kui::tr(ui,"No task selected","未选择任务"),13.0,p.muted); }
    let task .= s.tasks[index];
    var completed = task.progress;
    var total = task.total;
    if total == 0 {
        total = task.steps.len;
        for step in task.steps { if step.state == InboxStepState.Done { completed += 1; } }
    }
    let status = kui_ui::div(ui).flex_1().min_w_0().flex_row().gap(6.0).items_center()
        .child(kui::pro_progress_ring(ui,completed*1.0/max(1,total),14.0,p.muted,1.5).flex_none())
        .child(label(ui,task.status,13.0,p.ink).min_w_0().truncate())
        .child(label(ui,str(completed," / ",total),13.0,p.faint).flex_none());
    let props = kui_ui::div(ui).w_full().flex_none().flex_col().gap(4.0)
        .child(panel_row(ui,kui::tr(ui,"Status","状态"),status))
        .child(panel_row(ui,kui::tr(ui,"Project","项目"),label(ui,task.project,13.0,p.ink).truncate()))
        .child(panel_row(ui,kui::tr(ui,"Started","开始时间"),label(ui,task.started,13.0,p.ink).truncate()));
    var body = kui_ui::div(ui).w_full().flex_none().flex_col().gap(18.0)
        .child(kui_ui::paragraph_el(ui,task.goal,w,13.0,20.0,p.text)).child(props);
    let tray = if p.dark {kgpui::white().with_alpha(0.03)} else {kgpui::black().with_alpha(0.025)};
    var steps = kui_ui::div(ui).w_full().py_pad(8.0).px_pad(10.0).rounded(8.0).bg(tray).flex_col();
    for i in 0..task.steps.len {
        let step = task.steps[i];
        let done = step.state == InboxStepState.Done;
        let wait = step.state == InboxStepState.WaitingOnYou;
        let running = step.state == InboxStepState.RunningNow;
        let tone = if wait {p.amber} else if running {p.blue} else {p.line_strong};
        var line = kui_ui::div(ui).relative().w_full().h(28.0).flex_none().flex_row().items_center().gap(10.0);
        if i+1 < task.steps.len {
            line = line.child(kui_ui::div(ui).absolute().left(7.0).top(21.0).w(1.0).h(14.0).bg(p.line_strong));
        }
        var mark = kui_ui::div(ui).size(15.0).rounded_full().flex_none().flex_row().items_center().justify_center();
        if done {
            mark = mark.bg(p.blue).child(kui_ui::svg_el(ui,SVG_STEP_CHECK,11.0,24.0,p.panel));
        } else {
            mark = mark.border_1().border_color(tone);
            if wait || running { mark = mark.bg(tone.opacity(0.14)); }
        }
        line = line.child(mark).child(label(ui,step.label,13.0,if wait || running {p.ink} else {p.muted})
            .flex_1().min_w_0().truncate());
        if wait {
            line = line.child(kui_ui::div(ui).h(18.0).px_pad(6.0).bg(p.orange.opacity(0.15)).rounded(4.0)
                .child(label(ui,kui::tr(ui,"Needs you","待你决定"),11.0,p.amber_ink).font_medium()));
        }
        steps = steps.child(line);
    }
    body = body.child(kui_ui::div(ui).w_full().flex_none().flex_col().gap(8.0)
        .child(label(ui,kui::tr(ui,"Steps","执行步骤"),12.0,p.muted,19.0).font_medium()).child(steps));
    if task.artifacts.len > 0 {
        var files = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
        for name in task.artifacts { files = files.child(file_button(ui,action(base,"file"),name)); }
        body = body.child(kui_ui::div(ui).w_full().flex_col().gap(8.0)
            .child(kui_ui::div(ui).flex_row().items_center().gap(6.0)
                .child(label(ui,kui::tr(ui,"Artifacts","产物文件"),12.0,p.muted,19.0).font_medium())
                .child(label(ui,str(task.artifacts.len),12.0,p.faint))).child(files));
    }
    var decided = kui_ui::div(ui).w_full().flex_none().flex_col().gap(8.0)
        .child(label(ui,kui::tr(ui,"Decided","已决定"),12.0,p.muted,19.0).font_medium());
    var group = kui_ui::div(ui).w_full().p(3.0).flex_col().border_1().border_color(p.line).rounded(8.0);
    var any = false;
    for it in s.records {
        if !it.completed || it.task != task.name { continue; }
        any = true;
        group = group.child(button(ui,action(action(base,"decided"),it.id),it.question).w_full().p(8.0).gap(9.0).justify_start()
            .child(render_kind_glyph(ui,it.kind,true,it.done.answer == InboxAnswer.Decline,14.0,p).flex_none())
            .child(kui_ui::div(ui).flex_col().flex_1().min_w_0()
                .child(label(ui,it.question,12.5,p.ink,20.0).w_full().truncate())
                .child(label(ui,it.done_label(),11.5,p.muted,19.0).w_full().truncate())));
    }
    if any { body = body.child(decided.child(group)); }
    body
}
fn word_count(text: const u8[:]) -> i64 {
    var count: i64 = 0;
    var inside = false;
    for c in text {
        if c > 32 && !inside { count += 1; }
        inside = c > 32;
    }
    count
}
fn doc_pane(s: const AgentInboxScreen&, ui: kui_ui::Ui&, base: u64, a: const InboxArtifact&, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let ids: const u8[:][3] = ["bold","italic","code"];
    let flags: bool[3] = [s.bold,s.italic,s.code];
    var tools = kui_ui::div(ui).w_full().flex_row().items_center().gap(3.0).pb(8.0).border_b_1().border_color(p.line);
    for i in 0..3 {
        let color = if flags[i] {p.ink} else {p.muted};
        var btn = button(ui,action(base,ids[i]),ids[i]).size(26.0).selected(flags[i]);
        if flags[i] { btn = btn.bg(p.chip); }
        let symbol = if i == 0 {label(ui,"B",12.0,color).font_bold()} else if i == 1 {label(ui,"I",12.0,color)}
            else {kui::pro_icon(ui,kui::ProIcon.Code,14.0,color)};
        tools = tools.child(btn.child(symbol));
    }
    var doc = kui_ui::div(ui).w_full().flex_col().gap(10.0).child(tools)
        .child(kui_ui::paragraph_el(ui,a.title,w,15.0,22.0,p.ink,kui_ui::FontWeight.Medium));
    var words: i64 = 0;
    for text in a.paragraphs {
        words += word_count(text);
        let weight = if s.bold {kui_ui::FontWeight.SemiBold} else {kui_ui::FontWeight.Regular};
        let para = kui_ui::paragraph_el(ui,text,w,13.0,20.0,p.text,weight,if s.code {kui_ui::FontFamily.Mono} else {kui_ui::FontFamily.Sans});
        doc = doc.child(para);
    }
    let key = action(action(base,"artifact"),a.name);
    for j in 0..a.checklist.len {
        let entry = a.checklist[j];
        words += word_count(entry.label);
        let id = kui_ui::eid_index(key,j);
        doc = doc.child(button(ui,id,entry.label).role(kgpui::Role.CheckBox).checked(entry.checked)
            .w_full().py_pad(2.0).gap(8.0).justify_start().items_start()
            .child(kui::pro_check_draw(ui,action(id,"box"),entry.checked,14.0,true,p.primary).mt(2.0))
            .child(kui_ui::paragraph_el(ui,entry.label,w-22.0,13.0,19.0,if entry.checked {p.muted} else {p.ink})));
    }
    doc.child(label(ui,str(words," words"),11.5,p.faint).pt(8.0).h(26.0).border_t_1().border_color(p.line))
}
fn sheet_stats(a: const InboxArtifact&) -> i64,f64 {
    var count: i64 = 0;
    var total: f64 = 0.0;
    for row in a.rows {
        for text in row.cells {
            var end = text.len;
            while end > 0 && text[end-1] == '%' { end -= 1; }
            while end >= 2 && text[end-2..end] == "ms" { end -= 2; }
            var raw: u8[>..] = [];
            for b in text[..end] { if b != ',' { raw.push(b); } }
            let val,ok = parse_flt(trim(raw));
            if ok { count += 1; total += val; }
        }
    }
    return count,total;
}
fn sheet_pane(s: const AgentInboxScreen&, ui: kui_ui::Ui&, base: u64, a: const InboxArtifact&) -> kui_ui::El {
    let p = kui::pro_palette();
    let r = s.sheet_r;
    let c = s.sheet_c;
    let letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ";
    let value = if r < a.rows.len && c < a.rows[r].cells.len {a.rows[r].cells[c]} else {""};
    let bar = kui_ui::div(ui).w_full().h(28.0).border_1().border_color(p.line_strong).rounded(8.0).flex_row().items_center()
        .child(kui_ui::div(ui).w(46.0).h_full().border_r_1().border_color(p.line).flex_row().items_center().justify_center()
            .child(label(ui,str(letters[c..c+1],r+1),12.0,p.ink)))
        .child(label(ui,"fx",12.0,p.faint).w(24.0).text_center())
        .child(label(ui,value,12.0,p.ink).flex_1().min_w_0().truncate());
    var head = kui_ui::div(ui).w_full().h(24.0).px_pad(6.0).flex_row().items_center().bg(p.chip);
    for text in a.headers { head = head.child(label(ui,text,11.0,p.muted).px_pad(4.0).flex_1().min_w_0().truncate().font_medium()); }
    var table = kui_ui::div(ui).w_full().flex_col().border_1().border_color(p.line).rounded(8.0).overflow_hidden().child(head);
    let key = action(action(base,"artifact"),a.name);
    for i in 0..a.rows.len {
        var row = kui_ui::div(ui).w_full().h(26.0).px_pad(6.0).flex_row().items_center().border_t_1().border_color(p.line_soft);
        for j in 0..a.rows[i].cells.len {
            let on = i == r && j == c;
            let cell = a.rows[i].cells[j];
            var btn = button(ui,kui_ui::eid_index(key,100+i*12+j),cell).role(kgpui::Role.Cell).selected(on)
                .flex_1().min_w_0().h_full().rounded(0.0).px_pad(4.0).justify_start();
            if on { btn = btn.bg(p.blue.opacity(0.14)).border_1().border_color(p.blue); }
            row = row.child(btn.child(label(ui,cell,11.5,p.ink).min_w_0().truncate()));
        }
        table = table.child(row);
    }
    let count,total = a.sheet_stats();
    let stats = kui_ui::div(ui).w_full().flex_row().justify_end().gap(12.0)
        .child(label(ui,str("Count ",count),11.5,p.muted)).child(label(ui,str("Sum ",round(total) as i64),11.5,p.muted));
    kui_ui::div(ui).w_full().flex_col().gap(8.0).child(bar).child(table).child(stats)
}
fn before(a: const u8[:], b: const u8[:]) -> bool {
    for i in 0..min(a.len,b.len) { if a[i] != b[i] { return a[i] < b[i]; } }
    a.len < b.len
}
fn folder_order(a: const InboxArtifact&, q: const u8[:], asc: bool) -> i64[..32] {
    var order: i64[..32] = [];
    for i in 0..a.entries.len {
        let name = a.entries[i].name;
        if q.len > 0 && !kui::contains_ci(name,q) { continue; }
        order.push(i);
        var pos = order.len-1;
        while pos > 0 {
            let prev = a.entries[order[pos-1]].name;
            if name == prev || before(name,prev) != asc { break; }
            order[pos] = order[pos-1];
            pos -= 1;
        }
        order[pos] = i;
    }
    order
}
fn folder_pane(s: AgentInboxScreen&, ui: kui_ui::Ui&, base: u64, a: const InboxArtifact&, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let name = kui::tr(ui,"Name","名称");
    let sort = button(ui,action(base,"sort"),name).h(24.0).gap(4.0).child(label(ui,name,11.5,p.muted))
        .child(kui::pro_icon(ui,if s.sort_ascending {kui::ProIcon.ChevronUp} else {kui::ProIcon.ChevronDown},11.0,p.faint));
    var out = kui_ui::div(ui).w_full().flex_col().gap(8.0).child(s.search.field_view(ui,w))
        .child(kui_ui::div(ui).w_full().h(24.0).px_pad(6.0).border_b_1().border_color(p.line)
            .flex_row().items_center().justify_between().child(sort).child(label(ui,kui::tr(ui,"Size","大小"),11.5,p.muted)));
    let order = a.folder_order(s.search.value(),s.sort_ascending);
    let key = action(action(base,"artifact"),a.name);
    for i in order {
        let ent = a.entries[i];
        let on = ent.name == s.quick_look;
        let icon = if ent.is_folder {kui_ui::svg_el(ui,SVG_FILE_FOLDER,13.0,12.0,p.amber)} else {file_icon(ui,ent.name,13.0)};
        out = out.child(button(ui,action(key,ent.name),ent.name).w_full().h(30.0).px_pad(6.0).gap(8.0)
            .role(kgpui::Role.ListBoxOption).selected(on).bg(if on {p.accent_soft} else {kgpui::transparent_black()})
            .child(icon.flex_none()).child(label(ui,ent.name,12.5,p.ink).flex_1().min_w_0().truncate())
            .child(label(ui,ent.modified,11.5,p.faint).flex_none()).child(label(ui,ent.size,11.5,p.muted).flex_none()));
    }
    if s.quick_look.len > 0 {
        out = out.child(box(ui).mt(4.0).p(10.0).flex_row().gap(8.0).items_center()
            .child(label(ui,str("Quick Look · ",s.quick_look),12.0,p.text).flex_1().min_w_0().truncate())
            .child(button(ui,action(base,"ql-close"),"Close Quick Look").size(22.0).child(kui::pro_icon(ui,kui::ProIcon.Close,12.0,p.muted))));
    }
    out
}
fn artifact_pane(s: AgentInboxScreen&, ui: kui_ui::Ui&, base: u64, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let i = s.artifact_index();
    if i < 0 { return label(ui,kui::tr(ui,"Artifact not found","未找到该产物"),13.0,p.muted); }
    let a .= s.artifacts[i];
    let title = kui_ui::div(ui).w_full().flex_row().gap(10.0).items_center()
        .child(kui_ui::div(ui).size(28.0).flex_none().rounded(8.0).bg(p.chip).flex_row().items_center().justify_center().child(file_icon(ui,a.name,14.0)))
        .child(kui_ui::div(ui).flex_1().min_w_0().flex_col()
            .child(label(ui,a.name,13.0,p.ink,20.0).w_full().truncate().font_medium())
            .child(label(ui,a.updated,11.5,p.muted).w_full().truncate()));
    let content = match a.body {
        Document => s.doc_pane(ui,base,a,w),
        Sheet => s.sheet_pane(ui,base,a),
        Folder => s.folder_pane(ui,base,a,w),
        Code => {
            var lang: u8[>..] = [];
            for ch in a.language { lang.push(if ch >= 'a' && ch <= 'z' {ch-32} else {ch}); }
            kui_ui::div(ui).w_full().flex_col().rounded(8.0).bg(p.chip).overflow_hidden().border_1().border_color(p.line_soft)
                .child(kui_ui::div(ui).w_full().h(24.0).px_pad(10.0).flex_row().items_center().border_b_1().border_color(p.line_soft)
                    .child(label(ui,lang,10.5,p.muted).font_medium()))
                .child(kui_ui::div(ui).p(12.0).w_full().child(kui_ui::paragraph_el(ui,a.source,w-26.0,11.5,18.0,p.ink,
                    kui_ui::FontWeight.Regular,kui_ui::FontFamily.Mono)))
        },
    };
    kui_ui::div(ui).w_full().flex_col().gap(14.0).child(title).child(content)
}
fn suggestions(s: const AgentInboxScreen&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    var files = box(ui).flex_col().overflow_hidden();
    for i in 0..s.artifacts.len {
        let a .= s.artifacts[i];
        var b = button(ui,action(action(base,"file"),a.name),a.name).w_full().px_pad(10.0).py_pad(8.0).gap(9.0);
        if i > 0 { b = b.border_t_1().border_color(p.line); }
        files = files.child(b.child(file_icon(ui,a.name,15.0).flex_none())
            .child(kui_ui::div(ui).flex_1().min_w_0().flex_col()
                .child(label(ui,a.name,12.5,p.ink).font_medium().w_full().truncate())
                .child(label(ui,a.updated,11.5,p.muted).w_full().truncate())));
    }
    kui_ui::div(ui).w_full().flex_col().gap(8.0)
        .child(label(ui,kui::tr(ui,"Suggested artifacts","推荐产物"),12.0,p.muted).font_medium()).child(files)
}
fn pane_title(ui: kui_ui::Ui&, panel: PanelTab, task: const u8[:]) -> const u8[:],kui::ProIcon {
    if panel.kind == Pane.Task { return task,kui::ProIcon.Tasks; }
    if panel.kind == Pane.NewTab { return kui::tr(ui,"New tab","新标签页"),kui::ProIcon.Plus; }
    let icon = if !kui::contains_ci(panel.name,".") {kui::ProIcon.Folder} else if ends_with(panel.name,".csv") {kui::ProIcon.Filter}
        else if ends_with(panel.name,".json") {kui::ProIcon.Code} else {kui::ProIcon.PageDoc};
    return panel.name,icon;
}
fn inspector(s: AgentInboxScreen&, ui: kui_ui::Ui&, base: u64, shell: u64, shade: kgpui::Hsla) -> kui_ui::El {
    let p = kui::pro_palette();
    let w = s.shell.panel_width-42.0;
    let task_idx = s.current_task();
    let task = if task_idx < 0 {kui::tr(ui,"Task","任务")} else {s.tasks[task_idx].name};
    if s.loading || s.empty {
        var state = kui_ui::div(ui).w_full().flex_col().p(14.0).gap(16.0);
        if s.loading {
            state = state.child(skeleton(ui,140.0,16.0,shade)).child(skeleton(ui,w,44.0,shade));
            for _ in 0..3 { state = state.child(skeleton(ui,w*0.7,12.0,shade)); }
            state = state.child(skeleton(ui,w,128.0,shade));
        } else {
            state = state.min_h(240.0).items_center().justify_center().child(label(ui,kui::tr(ui,"No task is open","当前没有打开的任务"),13.0,p.muted));
        }
        return s.shell.inspector_panel(ui,shell,kui::tr(ui,"Task","任务"),kui::ProIcon.Tasks,state);
    }
    let active = s.panels[s.active_panel];
    let title,icon = pane_title(ui,active,task);
    let sid = action(base,"panel-tabs");
    let chosen = kui_ui::eid_index(base,100+s.active_panel);
    let available = w+8.0-24.0;
    let per = min(120.0,max(52.0,available/max(1,s.panels.len)-3.0));
    let scroll .= ui.state_of(sid);
    if scroll.int_val != s.active_panel+1 || abs(scroll.float_val-available) > 0.5 {
        let x = s.active_panel*(per+3.0);
        scroll.scroll_x = max(0.0,min(x,max(scroll.scroll_x,x+per-available)));
        scroll.int_val = s.active_panel+1;
        scroll.float_val = available;
    }
    var tabs = kui_ui::div(ui).id_u64(sid).relative().flex_1().min_w_0().h(26.0).flex_row().gap(3.0).overflow_x_scroll()
        .child(kui::pro_pill_indicator(ui,sid,chosen,8.0,p.chip,p.line.opacity(0.0),false));
    for i in 0..s.panels.len {
        let name,mark = pane_title(ui,s.panels[i],task);
        let selected = i == s.active_panel;
        let color = if selected {p.ink} else {p.muted};
        let tab = button(ui,kui_ui::eid_index(base,100+i),name).role(kgpui::Role.Tab).selected(selected)
            .h(26.0).w(per).min_w_0().pl(7.0).pr(4.0).gap(4.0).hover_bg(if selected {p.chip} else {p.hover})
            .child(kui::pro_icon(ui,mark,12.0,color).flex_none())
            .child(label(ui,name,12.0,color).flex_1().min_w_0().truncate())
            .child(button(ui,kui_ui::eid_index(base,150+i),str(kui::tr(ui,"Close ","关闭"),name)).size(15.0)
                .child(kui::pro_icon(ui,kui::ProIcon.Close,9.0,p.faint)));
        tabs = tabs.child(tab);
    }
    let strip = kui_ui::div(ui).w_full().h(39.0).flex_none().px_pad(10.0).py_pad(6.0).border_b_1().border_color(p.line_soft)
        .flex_row().items_center().gap(3.0).child(tabs)
        .child(button(ui,action(base,"new-tab"),kui::tr(ui,"New tab","新标签页")).size(22.0)
            .child(kui::pro_icon(ui,kui::ProIcon.Plus,13.0,p.muted)));
    let pane = match active.kind {
        Task => s.task_pane(ui,base,w),
        Artifact => s.artifact_pane(ui,base,w),
        NewTab => s.suggestions(ui,base),
    };
    let key = action(kui_ui::eid_hash(task),title);
    let body = kui_ui::div(ui).w_full().flex_col().child(strip)
        .child(kui_ui::div(ui).w_full().p(14.0).child(kui::pro_view_transition(ui,action(base,"pane"),key as i64,pane)));
    s.shell.inspector_panel(ui,shell,title,icon,body)
}

fn render(s: AgentInboxScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(s.id_str);
    let shell = action(base,"shell");
    let p = kui::pro_palette();
    let now = kui_ui::now_secs();
    if s.epoch < 0.0 { s.epoch = now; }
    s.events.resize(0);
    s.reply.id = action(base,"reply");
    s.reply.placeholder = kui::tr(ui,"Or tell it something else…","或者补充其他说明…");
    s.reply.label = s.reply.placeholder;
    s.answer.id = action(base,"answer");
    s.answer.placeholder = kui::tr(ui,"Write your answer…","输入你的回答…");
    s.answer.label = s.answer.placeholder;
    s.search.id = action(base,"folder");
    s.search.placeholder = kui::tr(ui,"Filter files…","筛选文件…");
    s.search.label = s.search.placeholder;
    let side = if s.standalone {0.0} else {s.shell.page_sidebar_width(ui,shell)};
    let inspector_w = if s.standalone {0.0} else {s.shell.page_panel_width(ui,shell)};
    let inset: f32 = if side == 0.0 {18.0} else if s.shell.panel_open && ui.viewport_w >= 860.0 {6.0} else {10.0};
    let w = if s.standalone {ui.viewport_w} else {max(1.0,ui.viewport_w-side-inspector_w-inset)};
    let narrow = w < 620.0;
    let list_w = if narrow {w} else if w < 740.0 {268.0} else {320.0};
    let detail_w = if narrow {w} else {w-list_w};
    s.update(ui,base,narrow,min(580.0,detail_w)-(if narrow {40.0} else {72.0}));
    let elapsed = (now-s.epoch) as f32;
    let alpha: f32 = if ui.reduced_motion {0.55} else {0.42+0.26*abs(sin(elapsed*0.9*TAU))};
    let shade = p.chip_hover.opacity(alpha);
    if s.loading && !ui.reduced_motion { ui.request_animation_frame(); }
    var page = kui_ui::div(ui).id_u64(base).role(kgpui::Role.Group).tab_index(0).relative().size_full().min_h_0().flex_row().bg(p.panel);
    let mobile_reading = s.reading && !s.empty;
    if !narrow || !mobile_reading { page = page.child(s.list_column(ui,base,narrow,list_w,shade)); }
    if !narrow || mobile_reading { page = page.child(s.reading_column(ui,base,narrow,detail_w,shade)); }
    page = page.child(kui_ui::div(ui).role(kgpui::Role.Status).aria_label(s.announcement[..]).absolute().size(0.0));
    if s.toast.len > 0 {
        let toast = kui::pro_timed_toast(ui,action(base,"toast"),s.timer,s.toast[..]);
        page = page.child(toast.max_w(max(60.0,w-32.0)).overflow_hidden());
    }
    if s.standalone { return page; }
    var panel = kui_ui::div(ui);
    if inspector_w > 1.0 { panel = s.inspector(ui,base,shell,shade); }
    let n = s.open_count();
    let count = str(n);
    let items: kui::ShellNavItem[5] = [
        kui::ShellNavItem {id:"thread",label:kui::tr(ui,"Thread","会话"),icon:kui::ProIcon.Thread},
        kui::ShellNavItem {id:"inbox",label:kui::tr(ui,"Inbox","收件箱"),icon:kui::ProIcon.Inbox,badge:if n == 0 || s.empty {""} else {count[..]}},
        kui::ShellNavItem {id:"tasks",label:kui::tr(ui,"Tasks","任务"),icon:kui::ProIcon.Tasks},
        kui::ShellNavItem {id:"memory",label:kui::tr(ui,"Memory","记忆"),icon:kui::ProIcon.Memory},
        kui::ShellNavItem {id:"settings",label:kui::tr(ui,"Settings","设置"),icon:kui::ProIcon.Settings},
    ];
    let groups: kui::ShellNavGroup[2] = [
        kui::ShellNavGroup {heading:"",start_idx:0,count:4},
        kui::ShellNavGroup {heading:kui::tr(ui,"Workspace","工作区"),start_idx:4,count:1},
    ];
    let prev = s.shell.active_nav;
    let root = s.shell.app_shell_page(ui,page,true,shell,s.workspace,s.user_name,s.email,items,groups,panel.idx,inspector_w);
    let nav = s.shell.active_nav;
    if nav != prev || ui.was_clicked(kui_ui::eid_index(shell,100+nav)) {
        let names: const u8[:][5] = ["Thread","Inbox","Tasks","Memory","Settings"];
        if nav >= 0 && nav < 5 { s.emit(AgentInboxEvent.Navigate,names[nav]); }
    }
    root
}

var previews: AgentInboxScreen[24] = [AgentInboxScreen {};24];
fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let s .= previews[ui.preview_slot];
    if ui.begin_demo("inbox:preview") { s = new(); }
    s.render(ui)
}
