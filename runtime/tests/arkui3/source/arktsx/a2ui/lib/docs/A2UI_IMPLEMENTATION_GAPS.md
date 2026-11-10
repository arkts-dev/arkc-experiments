# A2UI Implementation Gaps Checklist

**Generated:** 2026-04-13
**Last Updated:** 2026-04-13
**Specification Version:** v0.9
**Specification Location:** `arktsx/framework/lib/components/a2ui/specification/`

## Table of Contents

- [1. Protocol Message Handling](#1-protocol-message-handling)
- [2. Common Types](#2-common-types)
- [3. Component Catalog Implementation ⚠️](#3-component-catalog-implementation)
  - [Layout Components](#layout-components)
  - [Basic Display Components](#basic-display-components)
  - [Input Components](#input-components)
  - [Interactive Components](#interactive-components)
  - [Other Components](#other-components)
- [4. Functions](#4-functions)
- [5. Theme Support](#5-theme-support)
- [6. Data Model and Binding](#6-data-model-and-binding)
- [7. Client-to-Server Messages](#7-client-to-server-messages)
- [8. Transport and Metadata](#8-transport-and-metadata)
- [9. Validation and Error Handling](#9-validation-and-error-handling)
- [10. Overall Architecture](#10-overall-architecture)
- [11. Infrastructure and Experimental Components](#11-infrastructure-and-experimental-components)
- [Implementation Notes](#implementation-notes)
  - [Current State](#current-state)
  - [Priority Areas](#priority-areas)
  - [Files Overview](#files-overview)
  - [Next Steps](#next-steps)

## Overview
This document outlines the gaps between the A2UI v0.9 specification and the current implementation in the ArkTS framework. The checklist is organized by specification component and implementation status.

## Recent Implementation Progress (March-April 2026)

Significant progress has been made since the last update. Key implementations include:

### ✅ Major Features Implemented
1. **Template/ChildList support** (commit !454) - Dynamic child generation via `ChildrenTemplate` class
2. **Weighted layout system** (commit !500) - Shared layout system with `weight` property support
3. **Row/Column justify & align properties** - Now implemented via `WeightedFlowLayout` for proper layout alignment
4. **Universal weight property support** - `UseA2UIStyle` function applies `weight` as `flowWeight` for all components
5. **Theme system refactor** (commit !522) - Partial theme implementation with A2UIThemeTypography
5. **Image streaming** (commit !557) - Support for streaming image loading
6. **Password text fields** (commit !565) - Enhanced TextField with Obscured variant support
7. **Button improvements**:
   - **Borderless buttons** (commit !519) - Clickable container implementation (needs refactoring)
   - **Theme support** - Uses `ThemeStyle("Button", variant)` for styling
   - **Width property** - Optional fixed width via `width` (DynamicNumber)
   - **Secondary variant** - Default button style
   - **Text on buttons** (commit !463) - Content support for button labels
8. **PushReader integration** (commit !551) - Enhanced stream processing

### 🎯 Remaining Major Gaps
1. **Function implementations** - Validation, formatting, and action functions
2. **Client-to-server communication** - Standardized message formats
3. **Accessibility support** - Applying accessibility attributes to rendered components
4. **Complete theme support** - Full theme property application
5. **Transport abstraction** - A2A, AG‑UI, MCP, SSE, WebSocket bindings
6. **Stub components** - AudioPlayer, DateTimeInput

### 📊 Implementation Status Summary
- **Components**: 15/17 implemented (88%) - 2 stubs remain (AudioPlayer, DateTimeInput); Video de-stubbed in Video Stage 1 (2026-09)
- **Core Features**: 10/12 implemented (83%) - Weight property and justify/align now implemented
- **Infrastructure**: 6/10 implemented (60%) - Transport abstraction major gap
- **Overall**: ~75% complete

## 1. Protocol Message Handling (server_to_client.json)

- [x] **createSurface message handling**: Implemented in a2uiParser and surfaceManager (parsing and execution)
- [x] **updateComponents message handling**: Implemented in a2uiParser and surfaceManager (component creation and attachment)
- [x] **updateDataModel message handling**: Implemented with JSON Pointer path resolution (basic path mapping)
- [x] **deleteSurface message handling**: Implemented in surfaceManager
- [x] **Message envelope parsing**: Implemented in A2UIParser.processLine with version checking and message type dispatch

## 2. Common Types (common_types.json)

- [x] **ChildList type**: Template-based child generation implemented via `ChildrenTemplate` class (commit !454)
- [ ] **Checkable interface**: Missing `checks` property implementation for validation components
- [ ] **FunctionCall with object args**: Partial implementation – parses object args but stores only values in array (keys ignored)
- [ ] **ComponentId validation**: Missing validation that referenced components exist
- [x] **AccessibilityAttributes**: Parsed and stored in component options but **not applied** to rendered components

## 3. Component Catalog Implementation ⚠️ {#3-component-catalog-implementation}

### Layout Components
- [x] **Row**: Basic layout implemented with content lambda
  - [x] `children` property (ChildList) and template iteration support implemented (commit !454)
  - [x] `justify` property implemented (horizontal alignment) - passed to `WeightedFlowLayout`
  - [x] `align` property implemented (vertical alignment) - passed to `WeightedFlowLayout`
  - [x] `weight` property parsed and applied via shared layout system (commit !500)
  - [ ] `accessibility` attributes parsed but not applied to rendered components
  - [x] **Full theme support**: Uses `ThemeStyle("Flow", "Row")` with themed styling

- [x] **Column**: Basic layout implemented with content lambda
  - [x] `children` property (ChildList) and template iteration support implemented (commit !454)
  - [x] `justify` property implemented (vertical alignment) - passed to `WeightedFlowLayout`
  - [x] `align` property implemented (horizontal alignment) - passed to `WeightedFlowLayout`
  - [x] `weight` property parsed and applied via shared layout system (commit !500)
  - [ ] `accessibility` attributes parsed but not applied to rendered components
  - [x] **Full theme support**: Uses `ThemeStyle("Flow", "Column")` with themed styling

- [x] **List**: Scrollable layout implemented with direction and alignment support
  - [x] `direction` property implemented (Vertical/Horizontal) - determines ScrollableColumn/ScrollableRow
  - [x] `align` property implemented (Start, Center, End, Stretch) - sets content alignment
  - [x] Template iteration for dynamic child generation implemented (commit !454)
  - [x] `weight` property applied via `UseA2UIStyle` (sets `flowWeight` when weight > 0)
  - [ ] `accessibility` attributes parsed but not applied to rendered components
  - [x] **Full theme support**: Uses `ThemeStyle("Scrollable", "Column"/"Row")` with themed styling

- [x] **Card**: Container with shadow, rounded corners, and padding
  - [x] `weight` property applied via `UseA2UIStyle` (sets `flowWeight` when weight > 0)
  - [ ] `accessibility` attributes parsed but not applied to rendered components
  - [ ] Theme support not implemented

### Basic Display Components
- [x] **Text**: Dynamic string rendering with variant-based styling
  - [x] `weight` property applied via `UseA2UIStyle` (sets `flowWeight` when weight > 0)
  - [ ] `accessibility` attributes parsed but not applied to rendered components
  - [ ] Missing markdown support (specification requirement)
  - [x] Theme style implemented via A2UIThemeTypography (commit !522)

- [x] **Image**: URL loading with fit property and variant sizing
  - [x] `weight` property applied via `UseA2UIStyle` (sets `flowWeight` when weight > 0)
  - [ ] `accessibility` attributes parsed but not applied to rendered components
  - [x] Theme support partially implemented (commit !522)
  - [x] Uses DataLoader for remote images (functional)
  - [x] Image streaming support added (commit !557)

- [x] **Icon**: Icon name enum mapping to SVG paths (`icon-svgs.ets`)
  - [x] `weight` property applied via `UseA2UIStyle` (sets `flowWeight` when weight > 0)
  - [ ] `accessibility` attributes parsed but not applied to rendered components
  - [ ] Theme support not implemented
  - [x] Icon path lookup implemented via `getIconSvgPath()`

- [x] **Video**: Implemented (Video Stage 1, 2026-09) — composes `VideoView` from `arktsx.video`
  - [x] `weight` property applied via `UseA2UIStyle` (sets `flowWeight` when weight > 0)
  - [ ] `accessibility` attributes parsed but not applied to rendered components
  - [x] URL (http/https) or validated local `.mp4`/`.ivf` source; AV1 decode via the import-gated libgav1 backend
  - [x] First-frame poster at PREPARED, tap-to-play with sound (no autoplay), letterboxed `fit` (contain default)
  - [x] Error handling: invalid sources rejected at parse; engine failures surface via VideoView status/error states (missing backend names the import to add)
  - [x] `videoCompleted` server action on completion; one active video per surface
  - [ ] No seek bar / transport controls (tap toggle only); network sources are whole-file fetch, not progressive streaming

- [ ] **AudioPlayer**: Stub implementation – shows text label only
  - [x] `weight` property applied via `UseA2UIStyle` (sets `flowWeight` when weight > 0)
  - [ ] `accessibility` attributes parsed but not applied to rendered components
  - [ ] `description` property parsed but not used
  - [ ] No actual audio player UI
  - [ ] Missing audio playback controls, streaming, and visualization

### Input Components
- [x] **TextField**: Two-way binding with variant support (ShortText, LongText, Numeric, Obscured)
  - [x] `weight` property applied via `UseA2UIStyle` (sets `flowWeight` when weight > 0)
  - [ ] `accessibility` attributes parsed but not applied to rendered components
  - [ ] `validationRegexp` parsed but not enforced
  - [x] **Basic theme support**: Uses `UseA2UIStyle` for styling
  - [x] Functional text input with copy/paste support
  - [x] **Password text fields**: Obscured variant implemented (commit !565)
  - [x] All variants supported: LongText, Numeric, ShortText, Obscured

- [x] **CheckBox**: Two-way binding with displayStyle support (Checkbox, RadioButton)
  - [x] `weight` property applied via `UseA2UIStyle` (sets `flowWeight` when weight > 0)
  - [ ] `accessibility` attributes parsed but not applied to rendered components
  - [ ] Missing `checks` property for validation
  - [ ] Theme support not implemented
  - [x] Functional checkbox/radio button interaction

- [x] **ChoicePicker**: Two-way binding with displayStyle (Chips, Checkbox) and variant (MultipleSelection, MutuallyExclusive)
  - [x] `weight` property applied via `UseA2UIStyle` (sets `flowWeight` when weight > 0)
  - [ ] `accessibility` attributes parsed but not applied to rendered components
  - [ ] `filterable` property parsed but not used
  - [ ] Theme support not implemented
  - [x] Functional selection handling with dynamic options

- [x] **Slider**: Two-way binding with min/max/value handling
  - [x] `weight` property applied via `UseA2UIStyle` (sets `flowWeight` when weight > 0)
  - [ ] `accessibility` attributes parsed but not applied to rendered components
  - [ ] Possible bug in `updateDynamicNumber` call (passing resolved value instead of DynamicNumber)
  - [ ] Theme support not implemented
  - [x] Functional slider UI with value changes

- [ ] **DateTimeInput**: Stub implementation – shows text representation only
  - [x] `weight` property applied via `UseA2UIStyle` (sets `flowWeight` when weight > 0)
  - [ ] `accessibility` attributes parsed but not applied to rendered components
  - [ ] `enableDate` property parsed but not used
  - [ ] `enableTime` property parsed but not used
  - [ ] `min` property parsed but not used for validation
  - [ ] `max` property parsed but not used for validation
  - [ ] `label` property parsed but not displayed
  - [ ] Theme support incomplete for A2UI.DateTimeInput
  - [ ] Missing date/time picker UI component

### Interactive Components
- [x] **Button**: Action handling with variant support (Primary, Borderless, Secondary)
  - [x] `weight` property applied via `UseA2UIStyle` (sets `flowWeight` when weight > 0)
  - [ ] `accessibility` attributes parsed but not applied to rendered components
  - [ ] Missing `child` property (spec expects component ID, uses content lambda)
  - [ ] Missing `checks` property for validation
  - [x] **Partial theme support**: Uses `ThemeStyle("Button", variant)` for styling
  - [x] `width` property support (DynamicNumber) with optional fixed width
  - [x] Functional button click with action invocation
  - [x] **Borderless button**: Implemented as clickable container (commit !519) - TODO: needs refactoring
  - [x] Text on buttons support added (commit !463)
  - [x] Secondary variant support (default)

- [x] **Tabs**: Tab switching UI with dynamic content rendering
  - [x] `weight` property applied via `UseA2UIStyle` (sets `flowWeight` when weight > 0)
  - [ ] `accessibility` attributes parsed but not applied to rendered components
  - [ ] Theme support not implemented
  - [x] Functional tab navigation and content display

- [x] **Modal**: Basic modal with trigger/content references
  - [x] `weight` property applied via `UseA2UIStyle` (sets `flowWeight` when weight > 0)
  - [ ] `accessibility` attributes parsed but not applied to rendered components
  - [ ] Theme support not implemented
  - [ ] Missing full spec compliance (positioning, overlay, animations)
  - [x] Functional show/hide toggle with trigger/content rendering

### Other Components
- [x] **Divider**: Axis styling (horizontal/vertical) with basic rendering
  - [x] `weight` property applied via `UseA2UIStyle` (sets `flowWeight` when weight > 0)
  - [ ] `accessibility` attributes parsed but not applied to rendered components
  - [x] Theme support partially implemented (commit !522)
  - [x] Functional divider display with configurable axis

## 4. Functions (standard_catalog.json)

- [ ] **Validation functions**: `required`, `regex`, `length`, `numeric`, `email` – not implemented
- [ ] **Formatting functions**: `formatNumber`, `formatCurrency`, `formatDate`, `pluralize` – not implemented
- [ ] **Action functions**: `openUrl` – not implemented
- [x] **Logical functions**: `and`, `or`, `not` – implemented in localFunctions and registered in builtinFunctions map
- [ ] **Function registration**: Missing dynamic function registry for catalog functions

## 5. Theme Support

- [x] **Theme application**: Partial theme implementation with A2UITheme refactor (commit !522)
  - [x] A2UIThemeTypography for text styling
  - [x] Theme support for Row, Column, List, Divider, Image components
  - [x] `primaryColor` shorthand in `createSurface.theme` now drives the primary color and white on-primary text (fixes black-on-black primary buttons); `iconUrl` / `agentDisplayName` still unimplemented
- [ ] **Catalog-specific themes**: No support for theme schema from catalog

## 6. Data Model and Binding

- [x] **JSON Pointer resolution**: Basic path mapping exists in state.ets
- [x] **Collection scopes**: Template iteration with relative path resolution implemented (commit !454)
- [x] **Two-way binding**: Implemented for TextField, CheckBox, ChoicePicker, Slider
- [ ] **Data model synchronization**: Missing `sendDataModel` feature for client‑to‑server updates
- [x] **Path removal**: Supported via `updateDataModel` with null value (DeleteDynamicValueCommand)

## 7. Client-to-Server Messages

- [ ] **Action messages**: Server actions are invoked but no standardized client‑to‑server message format
- [ ] **Error messages**: No validation error reporting back to server
- [ ] **Client capabilities**: No `a2uiClientCapabilities` metadata exchange
- [ ] **Client data model**: No `a2uiClientDataModel` metadata for sendDataModel surfaces

## 8. Transport and Metadata

- [ ] **Transport abstraction**: No transport layer (A2A, AG‑UI, MCP, SSE, WebSocket bindings)
- [ ] **Metadata handling**: No metadata support for capabilities or data model synchronization
- [x] **Message framing**: JSONL stream support implemented in A2UIParser

## 9. Validation and Error Handling

- [ ] **Schema validation**: No JSON schema validation against catalog
- [ ] **Component validation**: Missing validator for structural links (parent‑child references)
- [ ] **Error reporting**: No standard `VALIDATION_FAILED` error format back to LLM
- [ ] **Progressive rendering**: No graceful handling of unresolved references during streaming

## 10. Overall Architecture

- [x] **Surface lifecycle**: Surface creation/deletion and multiple surface management implemented
- [ ] **Catalog switching**: No support for custom catalogs or catalogId validation
- [ ] **Root component requirement**: No enforcement of exactly one `root` component
- [x] **Component registry**: Basic map exists with template support (commit !454)
- [ ] **Performance optimization**: Missing memoization beyond basic DynamicValueResolver
- [x] **Layout system**: Shared layout system with weighted layout support (commit !500)

## 11. Infrastructure and Experimental Components

The following components exist in the codebase but are not part of the A2UI v0.9 specification:

- **`compact-system-prompt.ets`**: Compact syntax parser for system prompts
- **`compactSyntaxParser.ets`**: Parser for compact syntax notation
- **`streamProcessor.ets`**: Stream processing utilities
- **`smartyInteractiveStream.ets`**: Interactive stream handling for Smarty integration
- **`a2uiCommandReader.ets`**: Command reader for A2UI protocol
- **`surfaceFromReader.ets`**: Surface creation from command reader
- **`streamedApp.ets`**: Streamed application support

These components provide additional infrastructure for A2UI integration but are not covered by the specification.

## Implementation Notes

### Current State
- **Foundation classes**: Types, state management, renderer, and parser are functional.
- **Data flow**: Command pattern for updates integrated with protocol messages.
- **Dynamic values**: Core resolution mechanism exists with support for strings, numbers, booleans, and string lists.
- **Component rendering**: Renderer dispatches to component functions; child handling now supports ChildList/templates (commit !454).
- **Protocol support**: Full message parsing for createSurface, updateComponents, updateDataModel, deleteSurface.
- **Two‑way binding**: Implemented for most input components (TextField, CheckBox, ChoicePicker, Slider).
- **Theme support**: Partial theme implementation with A2UITheme refactor (commit !522).
- **Layout system**: Shared layout system with weighted layout support for Row and Column (commit !500).

### Priority Areas
1. **Function implementations** – Validation, formatting, and logical functions need registration
2. **Client‑to‑server communication** – Action messages, error reporting, capabilities exchange
3. **Validation and error handling** – Schema validation and progressive rendering
4. **Accessibility support** – Apply accessibility attributes to rendered components (parsed but not applied)
5. **Complete theme support** – Full theme property application and catalog-specific themes
6. **Complete stub components** – AudioPlayer, DateTimeInput (actual UI implementation)
7. **Transport abstraction** – A2A, AG‑UI, MCP, SSE, WebSocket bindings
8. **Component property completion** – Implement `validationRegexp` for TextField, `checks` for validation components, `filterable` for ChoicePicker

### Files Overview
- **`types.ets`**: Core type definitions and parsers (updated with template support)
- **`state.ets`**: State management and dynamic value resolution (updated with template support)
- **`renderer.ets`**: Component dispatch (updated with template child handling)
- **`surface.ets`**: Surface management (demo/stub implementation)
- **`a2uiParser.ets`**: JSONL message parsing (complete for v0.9 messages)
- **`surfaceManager.ets`**: Surface lifecycle and command execution (complete)
- **`localFunctions.ets`**: Local function implementations (logical, formatString)
- **`layout.ets`**: Shared layout system with enums and utilities (new, commit !500)
- **`a2uiTheme.ets`**: Theme definitions and styling (updated, commit !522)
- **Component files**: Each component has parsing and rendering; some are stubs (AudioPlayer, DateTimeInput)
- **`specification/`**: Contains full A2UI v0.9 specification JSON schemas and documentation

### Next Steps
1. Add function implementations and register them in builtinFunctions map
2. Implement client‑to‑server message formats (actions, errors, capabilities)
3. Add validation and error handling (schema validation, error reporting)
4. Apply accessibility attributes to rendered components (currently parsed but not applied)
5. Complete theme support (iconUrl, agentDisplayName, catalog-specific themes; `primaryColor` is now honored)
6. Add transport abstraction (A2A, AG‑UI, MCP, SSE, WebSocket)
7. Complete stub components (AudioPlayer, DateTimeInput) - implement actual UI
8. Implement `validationRegexp` for TextField (parsed but not enforced)
9. Implement `checks` property for validation components (Button, CheckBox)
10. Implement `filterable` property for ChoicePicker (parsed but not used)
11. Implement `child` property for Button (spec expects component ID, currently uses content lambda)
12. Enhance performance with memoization and efficient component registry updates

