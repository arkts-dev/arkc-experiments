

ARKUI3 OVERVIEW

  ArkUI3 is a declarative UI framework for building ArkTS applications.
  It compiles .ets source files to ArkTS bytecode (.abc) and runs them on
  the Panda runtime with native graphics, layout, and window backends.

  The framework provides a component-based UI system with memoized
  rendering, multiplatform support (desktop, OpenHarmony, Android, iOS),
  and native bindings for libc, I/O, graphics, and networking.


ARKTS LANGUAGE

  ArkTS is a statically-typed language for application development. Source
  files use the .ets extension and compile to .abc bytecode via the ArkTS
  compiler (es2panda), then run on the Panda virtual machine.

  Applications are composed of @memo-annotated components, reactive state
  via rememberMutableState, and launched through RunApplication.

  For the full list of ArkTS language features, compiler options, and the
  project build configuration format, run:

    arkts help


ARKTS LANGUAGE SERVER

  arktsi is the ArkTS language server, providing "findByName" method
  to navigate to specific symbol, instead of grepping all packages. Use
  "arktsi" when you need to find definition of some class/function/type,
  avoiding raw grep search.

  Prerequisites: arktsi requires a project set up with dependencies
  installed. Create a project and install its packages first:

    arkui3 create my-app && cd my-app
    arkts apm install

  After installation, run the language server:

    arktsi findByName <path/to/project> <symbolNames...>

  Always run arktsi for project, where you have performed install, even
  when you're looking for symbol from some transitive dependencies. Never
  try to invoke this utility directly on SDK packages.

  Output convention: when a diagnostic result is unavailable, arktsi
  prints N/A. All useful information goes to stdout; stderr is reserved
  for pure log output and diagnostics, ensuring scripts can pipe stdout
  safely while capturing errors from stderr.

  Example:

    arktsi findByName path/to/project assert Button Column


GETTING STARTED

  Create a new project, then build and run it:

    arkui3 create my-app
    cd my-app
    arkui3 build
    arkui3 run

  Build for a device platform:

    arkui3 build --platform ohos
    arkui3 build --platform android


CODING STANDARDS

  Before writing your first ArkUI3 application, read the Coding Standards
  guide. It documents the rules and conventions that keep ArkTS code
  correct and reactive, and it covers the pitfalls that cause the most
  common bugs:

    - @memo anti-patterns that silently break reactivity (stale state
      snapshots, I/O in memo bodies, loops vs. RepeatByArray, etc.).
    - When to use remember() vs. memoize() vs. rememberMutableState().
    - Special modules limitations.
    - ArkTS-specific pitfalls: .toInt() instead of `as int32`, the `!`
      smart-cast limitation, and DirectBuffer for binary data.

  Open the file directly at:

    {{CODING_STANDARDS_PATH}}


INCREMENTAL ENGINE

  The Incremental Engine is ArkUI3's reactivity core — what makes @memo
  components and rememberMutableState work. The Coding Standards above tell
  you which patterns to avoid; this guide explains the model behind them so
  you can reason about scope identity, parameter tracking, and which helpers
  are valid inside @memo versus outside it:

    - How the compiler rewrites @memo functions (the __memo_context_type
      and __memo_id_type parameters) and why call site = identity.
    - The @memo, @memo_entry, @memo_intrinsic, @memo_skip annotations and
      when each applies.
    - The remember family: remember vs. memoize vs. rememberMutableState
      vs. rememberDisposable, and what each recomputes on.
    - Where you CAN and CANNOT use @memo or the remember* helpers
      (constructors, field initializers, plain callbacks, loops).
    - rememberMutableState vs. mutableState — which one needs the memo
      context and which one works anywhere.

  Open the file directly at:

    {{INCREMENTAL_ENGINE_PATH}}


DEBUGGING APPLICATIONS

  Grasp is the SDK tool for inspecting and driving a running application.
  Use it to see what your UI actually looks like and to interact with it,
  so you are not programming blind.

  With grasp you can:

    - Capture a screenshot of the live window to read real colors and layout.
    - Dump the mounted component tree (coordinates, types, text content).
    - Inject clicks, swipes, key presses, and type into text fields.

  Two binaries ship in the SDK bin/ folder:

    grasp-server          WebSocket + MCP hub the apps connect to.
    grasp                 CLI client you drive from your terminal.

  Minimal Linux host flow (see "Debugging_with_Grasp.md" below for details):

    grasp-server &
    GRASP_PROXY=myapp@localhost:4001 arkui3 run
    grasp list
    grasp screenshot myapp shot.png
    grasp click myapp 120 240

  Ensure you have graspUrl set in RunApplication options:

    RunApplication(YourApp, {
      appTitle: "Your App Title",
      graspUrl: getGraspProxyEnv(),
    })

  For the full command reference, gesture examples, and an end-to-end
  debugging loop, open the topic document:

    Debugging_with_Grasp.md      (in the docs folder printed below)


FRAMEWORK TOPICS

  The following markdown documents describe the framework in depth. Each
  covers a specific subsystem or component with its exports, API, and
  dependencies. Open them directly to learn how to use that part of the
  framework in your application.

  The documents are installed alongside this CLI at:

    {{DOCS_DIR}}

  FOUNDATION

    Component_System.md
      Base component architecture that all UI components build upon.
    Component_Registry.md
      Complete catalog of UI components available in the framework.
    Layout_System.md
      Positions and sizes components via two layers of layout primitives.
    Theming_Engine.md
      Multi-layer theming with dark/light mode and extensible style builders.
    Rendering_Engine.md
      Translates the component tree into pixels via measure, layout, and draw.
    State_Management.md
      Reactive state system using positional memoization for recomputation.
    Window_Management.md
      Window lifecycle, multi-window support, and cross-platform backends.

  DESIGN

    OpenHarmony_UX_App_Prompt.md
      Universal OpenHarmony UX design language applied to generated apps:
      theme-derived colors, 8vp grid, spacing scale, capsule buttons,
      12vp card radius, type ladder, motion curves, multi-device adaptation.

  COMPONENTS

    Animated_Components.md
      Built-in animated UI components using MutableAnimatedState and curves.
    Button.md
      Interactive button component with multiple visual variants.
    Canvas.md
      Custom drawing surface for arbitrary 2D graphics rendering.
    Checkbox.md
      Selection components including checkbox and radio button.
    ComboBox.md
      Dropdown selection component with optional editable text input.
    Divider.md
      Visual separator line drawn between content sections.
    Dropdown.md
      Overlay dropdown component for selection menus.
    Image.md
      Image display component supporting multiple formats and sources.
    Slider.md
      Range slider component with drag and scroll interaction support.
    Spacer.md
      Spacing components used for layout control.
    Stepper.md
      Numeric stepper with increment and decrement controls.
    Tabs.md
      Tabbed navigation component with animated transitions.
    Text.md
      Rich text display component with inline fragments and selection.
    TextField.md
      Text input component with keyboard, selection, and editing support.
    ToggleButton.md
      Animated toggle switch component.

  ADVANCED

    Animation_System.md
      Time-based animations, easing curves, and transitions.
    Gesture_Recognizer.md
      Dual-path gesture recognition for single and multi-pointer interactions.
    Lazy_Containers.md
      Virtualized rendering for large lists and grids.
    Persistent_Settings.md
      Reactive key-value storage with automatic JSON file persistence.
    Scrolling_System.md
      Scrollable containers with fling physics and lazy loading.
    Shader_Effects_and_Avatars.md
      SKSL-based shader effects and avatar rendering.
    Surface.md
      Surface rendering component for layered drawing operations.
    UIDrawer.md
      Low-level drawer component for basic event handling.

  DEBUGGING

    Debugging_with_Grasp.md
      Inspect and drive a running app: screenshots, UI tree, gestures, input.


COMMANDS

  arkui3 create <name>      Create a new ArkUI3 project from a template.
  arkui3 build              Build the project (default platform: the host — linux or macos).
  arkui3 run                Build and launch the application.
  arkui3 log                Show logs from the running application on a device.
  arkui3 download <res>     Download platform dependencies (SDK, command-line tools).
  arkui3 tool               Aggregation of small single-purpose utilities.

  Pass --help to any command for its options (e.g. arkui3 build --help).


BUGS

{{BUGS_CONTENT}}

FURTHER READING

  For ArkTS language features and compiler configuration, run arkts help.
