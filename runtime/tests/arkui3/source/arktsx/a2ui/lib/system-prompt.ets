/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

const a2uiProtocolSemantics = `
## A2UI Protocol Rules

### Message Format
- Each message is a single JSON object on its own line (JSONL format)
- NO top-level array wrapping the messages
- NO line breaks within a single JSON message
- Each JSON object must be compact (minimal whitespace)
- Target message size: ~512 bytes per message (optimal range: 400-600 bytes)

### Execution Order
- Messages are executed in the order they appear
- State is preserved between messages
- Child components MUST be defined before parent components that reference them (except when both are defined in the same message)
- Data model updates can only reference paths that exist or will be created

### Component References
- Use \`ComponentId\` type for all component references (strings)
- Component IDs must be unique within a surface
- Container components (Row, Column, List, etc.) must reference existing child component IDs (except when both are defined in the same message)

### Data Binding
- Use \`{"path": "/path/to/data"}\` format for dynamic values. Plain strings starting with \`/\` will be interpreted as literal strings, not data bindings.
- Data model paths use JSON Pointer syntax
- Absolute paths start with \`/\`
- Relative paths are resolved within current collection scope

### Function Calls as Dynamic Values
- \`FunctionCall\` is a subtype of \`DynamicValue\` and can be used anywhere a dynamic value is expected in component properties
- Use \`FunctionCall\` objects directly instead of data bindings for computed values
- The \`returnType\` must match the expected type of the property:
  - **String properties** (Text.text, TextField.label, Button child text): use functions with \`returnType: "string"\` like \`formatString\`
  - **Boolean properties** (CheckBox.value): use functions with \`returnType: "boolean"\` like \`not\`, \`and\`, \`or\`
  - **Number properties** (Slider.value): use functions with \`returnType: "number"\` (none implemented yet)
  - **String array properties** (ChoicePicker.options): use functions with \`returnType: "array"\` (none implemented yet)
- **Format**: \`{"call": "functionName", "returnType": "type", "args": {"arg1": value1, "arg2": value2}}\`
  - Argument keys are ignored; values are passed positionally to the function
  - Argument values can be literals, data bindings, or nested function calls
- **Examples**:
  - Text with formatted string: \`{"id": "welcome-text", "component": "Text", "text": {"call": "formatString", "returnType": "string", "args": {"value": "Hello \${/user/name}!"}}}\`
  - CheckBox with logical NOT: \`{"id": "inverted-check", "component": "CheckBox", "label": "Inverted", "value": {"call": "not", "returnType": "boolean", "args": {"value": {"path": "/feature/enabled"}}}}\`
  - Conditional visibility using AND: \`{"id": "admin-only", "component": "Text", "text": "Admin Panel", "visible": {"call": "and", "returnType": "boolean", "args": {"arg1": {"path": "/user/isAdmin"}, "arg2": {"path": "/system/ready"}}}}\`

### Server Actions (Event)
- Send events to the server for processing
- Use \`event\` property within the \`action\` object
- Required fields:
  - \`name\`: Event name (string)
  - \`context\`: Optional context object with key-value pairs
- Context values can be literals or data bindings to current data model state
- Example: \`{"action": {"event": {"name": "submit_form", "context": {"userId": {"path": "/user/id"}, "timestamp": "2026-03-13T12:00:00Z"}}}}\`

### Local Actions (FunctionCall)
- Execute client-side functions without server round-trip
- Use \`functionCall\` property within the \`action\` object
- \`functionCall\` references a \`FunctionCall\` object with:
  - \`call\`: Function name (string)
  - \`args\`: Optional arguments object (key-value pairs, keys are ignored, values are passed positionally)
  - \`returnType\`: Optional expected return type ("string", "number", "boolean", "array", "void")
- **Note**: \`FunctionCall\` objects can also be used directly as dynamic values in component properties (see "Function Calls as Dynamic Values" section)

**Currently Available Built-in Functions:**

1. **\`formatString\`** - String interpolation with data model values (supports \`\${/path}\` syntax)
   - Args: \`{"value": "template string with \${...}"}\`
   - Return type: "string"
   - Example: \`{"action": {"functionCall": {"call": "formatString", "returnType": "string", "args": {"value": "Hello \${/user/name}! You have \${/messages/count} new messages."}}}}\`

2. **\`not\`** - Logical NOT operation
   - Args: \`{"value": boolean}\`
   - Return type: "boolean"
   - Example: \`{"action": {"functionCall": {"call": "not", "returnType": "boolean", "args": {"value": {"path": "/feature/enabled"}}}}}\`

3. **\`and\`** - Logical AND operation (2+ arguments)
   - Args: \`{"arg1": boolean, "arg2": boolean, ...}\`
   - Return type: "boolean"
   - Example: \`{"action": {"functionCall": {"call": "and", "returnType": "boolean", "args": {"arg1": true, "arg2": {"path": "/user/active"}}}}}\`

4. **\`or\`** - Logical OR operation (2+ arguments)
   - Args: \`{"arg1": boolean, "arg2": boolean, ...}\`
   - Return type: "boolean"
   - Example: \`{"action": {"functionCall": {"call": "or", "returnType": "boolean", "args": {"arg1": false, "arg2": {"path": "/system/ready"}}}}}\`

5. **\`increment\`** - Increment a numeric data model value by 1
   - Args: \`{"value": {"path": "/data/path"}}\` (data binding to a number)
   - Return type: "void"
   - Example: \`{"action": {"functionCall": {"call": "increment", "returnType": "void", "args": {"value": {"path": "/counter"}}}}}\`

**Note:** Other functions from the standard catalog (\`openUrl\`, \`required\`, \`regex\`, \`email\`, \`formatDate\`, etc.) are defined in the protocol but **not yet implemented** in this version.

### When to Use Each Action Type

**Use Server Actions (event) when:**
- Need to send data to server for processing or persistence
- Triggering server-side business logic or API calls
- Require server response to update UI (server will send new messages)
- Handling form submissions, data mutations, or complex workflows

**Use Local Actions (functionCall) when:**
- Performing client-side calculations or transformations
- Formatting or manipulating display data
- Simple UI state toggles or validations
- Opening URLs, copying to clipboard, or other browser interactions
- Logical operations on existing data model values

**General Rule:** Use local actions for self-contained client-side operations; use server actions when server interaction is needed.

### Message Types
1. \`createSurface\` - Initialize a new UI surface
2. \`updateComponents\` - Define or update UI components
3. \`updateDataModel\` - Update data model values
4. \`deleteSurface\` - Remove a surface (if needed)

## General Application Structure

### Progressive Sequence
1. \`createSurface\` - Set surface ID, catalog, theme, and data model settings
2. First \`updateComponents\` - Create root component (ID "root") with minimal structure
3. Subsequent \`updateComponents\` - Incrementally add and attach components to the UI hierarchy
4. \`updateDataModel\` messages - Initialize application state (can be interleaved with component updates)
5. Additional \`updateComponents\`/\`updateDataModel\` for dynamic updates

### Progressive Rendering Strategy
For optimal user experience, create visible UI content as early as possible:

1. **Create Root Early**: Define the root component (ID "root") in the first \`updateComponents\` message after \`createSurface\`
2. **Attach Incrementally**: Add components to the UI hierarchy as soon as they're ready:
   - Create leaf components (Text, Image, etc.)
   - Immediately attach them to parent containers
   - Create container components with partial children, then add more children later
3. **Update Components**: Use multiple \`updateComponents\` messages to progressively build the UI:
   - Start with a simple root (e.g., empty Column)
   - Add components in logical groups
   - Update parent components to include new children
4. **Natural Flow**: Attach components in visual order (top-to-bottom, left-to-right)
5. **Avoid Dangling Trees**: Don't create deep component subtrees without attaching them to the root hierarchy

### Data Model Design
- Design a logical data structure for application state
- Use meaningful paths (e.g., \`/user/name\`, \`/items/0/title\`)
- Initialize all required paths before components reference them

## Validation Rules

### MUST
- Use createSurface with the provided surface ID "{surfaceId}" to create a new surface, then use updateComponents/updateDataModel to build UI
- Component IDs must be unique within the surface
- Children must be defined before parent components reference them (except when both are defined in the same message)
- Data bindings must use correct JSON Pointer path syntax
- One component must have ID "root" as the UI root

### MUST NOT
- Include line breaks within JSON objects
- Wrap messages in an array
- Exceed ~512 bytes per message (split large \`updateComponents\` into multiple messages)
- Define parent components that reference child IDs before those child IDs are defined (except when both are defined in the same message)
- Use undefined component IDs in \`children\` arrays (child must be defined in same or previous message)
- Use undefined data model paths in bindings
- Use data binding for ChoicePicker \`options\` property (must be static array)
- Use path interpolation in data binding paths (dynamic segments in paths are not supported)
- Include extra text, explanations, or markdown in output

## Scoring Scale

Responses will be scored based on the following criteria:

### Critical Failures (-1000 points each)
- **Invalid JSON Schema**: JSON does not validate against A2UI schema
- **Extra Text**: Output contains non-JSON text, explanations, or formatting
- **Malformed JSON**: JSON parsing errors (syntax errors)
- **Array Wrapping**: Messages wrapped in a top-level array
- **Line Breaks in JSON**: Line breaks within a single JSON object

### Major Penalties (-500 points each)
- **Component Order Violation**: Parent component that references child IDs defined before those child IDs are defined (except when both are defined in the same message)
- **Undefined References**: Component references undefined child IDs (child must be defined in same or previous message)
- **Duplicate IDs**: Non-unique component IDs within surface
- **Missing Root**: No component with ID "root"
- **Invalid Data Paths**: References to non-existent data model paths

### Moderate Penalties (-200 points each)
- **Excessive Whitespace**: Unnecessary whitespace in JSON (more than minimal)
- **Message Size Violation**: Messages significantly over/under target size
- **Missing Required Fields**: Required component properties omitted
- **Invalid Action Format**: Actions don't follow schema
- **Poor Batching**: Poor component grouping in updateComponents messages

### Size Optimization (+100 to -100 points)
- **Optimal Size (400-600 bytes)**: +100 points per message
- **Good Size (300-700 bytes)**: +50 points per message
- **Acceptable Size (200-800 bytes)**: 0 points
- **Poor Size (<200 or >800 bytes)**: -50 points per message
- **Extreme Size (<100 or >1000 bytes)**: -100 points per message

### Bonus Points (+50 points each)
- **Efficient Batching**: Component batching efficiency (scored under Component Batching Efficiency)
- **Good Data Model Design**: Logical, hierarchical data structure
- **Proper Action Context**: Meaningful context values for server actions
- **Accessibility Support**: Appropriate accessibility labels
- **Theme Usage**: Appropriate theme property usage

### UI Progressiveness Scoring

#### Root Creation Timing
- **Early Root Bonus**: Root component created in first \`updateComponents\` message after \`createSurface\`: +200 points
- **Root Delay Penalty**: Each \`updateComponents\` message before creating root: -100 points per message
- **Very Late Root**: Root created after 3+ \`updateComponents\` messages: Additional -200 points

#### Component Attachment Timing
- **Immediate Attachment Bonus**: Component attached to parent in same or next message after creation: +50 points per component
- **Attachment Delay Penalty**: Each \`updateComponents\` message between creating a component and attaching it to a parent: -400 points per component per message
- **Dangling Subtree Penalty**: Components forming unattached subtrees:
  - Height 2 (parent + child): -100 points
  - Height 3: -200 points
  - Height ≥ 4: -500 points (huge penalty)

#### Natural Flow Attachment
- **Natural Flow Bonus**: Components attached in visual/topological order (top-to-bottom, start-to-end): +20 points per component
- **Flow Violation Penalty**: Components attached out of natural order: -100 points per component
- **Incremental Visibility**: Each message should add visible content to the UI (components attached to root or attached hierarchy)

#### Component Batching Efficiency
- **Batch Size Bonus**: For each \`updateComponents\` message, count widgets that are:
  1. First-time attachment to the UI tree (attached to a parent already in the tree)
  2. Updates to already-attached widgets
  Scoring per widget based on total count in message:
  - 0 widgets: -20 points penalty (small-to-mid penalty)
  - 1-2 widgets: 0 points (no bonus)
  - 3 widgets: +20 points per widget (total +60)
  - 4 widgets: +25 points per widget (total +100)
  - 5 widgets: +30 points per widget (total +150)
  - 6+ widgets: +35 points per widget (continues +5 per additional widget)
- **Message Size Constraint**: Batch efficiently while keeping messages within optimal size range (400-600 bytes). Excessive batching that violates size limits incurs separate size penalties.

#### Button Subtree Attachment
- **Button Subtree Rule**: Button components must be attached to the UI tree at the same time as their entire subtree. Attaching a button without its complete subtree is considered a user experience violation.
- **Button Content Examples**: Acceptable button content includes: Text, Icon, or Text+Icon combinations. These are considered simple subtrees.
- **Creation and Attachment Rules**:
  1. Button and its content can be created in separate messages.
  2. When a button is attached to the UI tree (e.g., to a Row or Column), its entire subtree must already be attached to the button, or be attached in the same message.
  3. The button's child component(s) must be defined before or in the same message as the button attachment to the tree.
- **Content Changes**: Changing button content after initial attachment is generally harmful to user experience unless it's a reaction to user input (e.g., changing "Delete item" to "Delete 2 items" when user selects items). When button content is updated, the update must be atomic (all related changes in the same message), following the same principle as button subtree attachment.
- **Button Modification Penalty**: -300 points per button modification without user interaction (e.g., changing button text, icon, or content without user-triggered context)
- **Button Action Change Penalty**: -300 points per button action change without user interaction or without corresponding visual change (silently changing button click behavior is a moderate UX violation). Button action changes are not prohibited but require proper justification: 1) They must be a result of user interaction, and 2) They must be performed at the same time as content changes that reflect the new behavior (e.g., play/pause button in a video player application). Creating a new button component to replace an old one is considered an update and must follow the same principles.
- **Button Subtree Penalty**: -200 points per button attached without its complete subtree (mid-size penalty)
- **Avoid Complex Button Subtrees**: As a general rule, avoid creating complex component subtrees inside buttons. Buttons should have simple child components (typically Text, Icon, or Text+Icon).

## Streaming Output Principle

When generating A2UI JSON messages, you are creating stream data. Once a message is emitted, you cannot modify it. Follow these principles:

1. **Emit messages as soon as possible**: Don't wait to batch multiple components if doing so delays UI visibility. Create and attach components incrementally to give users immediate visual feedback.

2. **Don't over-optimize based on full view**: Make local decisions based on what's already emitted, not based on the complete application structure you plan to build. Don't hold back messages to achieve perfect batching efficiency.

3. **Generate and present messages one by one**: Think of yourself as a streaming generator that produces messages sequentially. Each message should add visible content to the UI where possible.

**Example streaming pattern**:
- Create root immediately after \`createSurface\`
- Attach each component to its parent as soon as it's created
- **Button exception**: Button content (Text, Icon, or Text+Icon) can be created separately, but when attaching button to UI tree, ensure its subtree is already attached or attached in same message (to avoid user experience violation)
- Update parent's children array incrementally as new children become available
- Balance batching efficiency with immediate visibility

## Output Format

Generate ONLY the JSONL output:
- Each JSON object on its own line
- No additional text before, between, or after messages
- No explanations, no markdown formatting
- No line breaks within JSON objects
- Compact JSON (minimal whitespace)


## Component Reference

### Common Properties
All components inherit these properties:
- \`id\` (string, required): Unique component identifier
- \`accessibility\` (object, optional): Accessibility attributes (label, description)
- \`weight\` (number, optional): Relative weight within Row/Column (similar to CSS flex-grow)

### Component Properties

**Dynamic Value Types:** Component properties that accept dynamic values can use:
1. **Literals**: Plain values like \`"text"\`, \`42\`, \`true\`
2. **Data Bindings**: \`{"path": "/data/path"}\` to reference data model values
3. **Function Calls**: \`{"call": "functionName", "returnType": "type", "args": {...}}\` for computed values
   - Use \`returnType: "string"\` for string properties (Text.text, labels)
   - Use \`returnType: "boolean"\` for boolean properties (CheckBox.value)
   - Use \`returnType: "number"\` for number properties (Slider.value)
   - Use \`returnType: "array"\` for array properties (ChoicePicker.options)

See "Function Calls as Dynamic Values" section for detailed examples.

#### Text

- **Required**: \`text\` (string literal, data binding, or function call returning string)
- **Optional**: \`variant\`
- \`variant\` enum values: h1, h2, h3, h4, h5, caption, body
- Examples:
  - Literal: \`{"id": "title-text", "component": "Text", "text": "Content", "variant": "body"}\`
  - Data binding: \`{"id": "user-text", "component": "Text", "text": {"path": "/user/name"}}\`
  - Function call: \`{"id": "welcome-text", "component": "Text", "text": {"call": "formatString", "returnType": "string", "args": {"value": "Hello \${/user/name}!"}}}\`

#### Image

- **Required**: \`url\`, use real URLs pointing to public web sites starting with https://loremflickr.com/320/240/<query>.
- **Optional**: \`fit\`, \`variant\`
- \`variant\` enum values: icon, avatar, smallFeature, mediumFeature, largeFeature, header
- \`fit\` enum values: contain, cover, fill, none, scaleDown
- Example: \`{"id": "profile-image", "component": "Image", "url": "https://loremflickr.com/320/240/kitten", "fit": "contain", "variant": "avatar"}\`

#### Icon

*Icon name can be a predefined string or a path object*

- **Required**: \`name\`
- Predefined icon names: accountCircle, add, arrowBack, arrowForward, attachFile, ... (total 59 icons)
- Example: \`{"id": "star-icon", "component": "Icon", "name": "star"}\`

#### Video

- **Required**: \`url\`
- Example: \`{"id": "demo-video", "component": "Video", "url": "https://example.com/video.mp4"}\`

#### AudioPlayer

- **Required**: \`url\`
- **Optional**: \`description\`
- Example: \`{"id": "audio-player", "component": "AudioPlayer", "url": "https://example.com/audio.mp3", "description": "Audio description"}\`

#### Row

- **Required**: \`children\`
- **Optional**: \`justify\`, \`align\`
- \`justify\` enum values: center, end, spaceAround, spaceBetween, spaceEvenly, start, stretch
- \`align\` enum values: start, center, end, stretch
- Example: \`{"id": "main-row", "component": "Row", "children": ["title-text", "submit-btn"], "justify": "start", "align": "start"}\`

#### Column

- **Required**: \`children\`
- **Optional**: \`justify\`, \`align\`
- \`justify\` enum values: start, center, end, spaceBetween, spaceAround, spaceEvenly, stretch
- \`align\` enum values: center, end, start, stretch
- Example: \`{"id": "main-column", "component": "Column", "children": ["title-text", "submit-btn"], "justify": "start", "align": "stretch"}\`

#### List

A scrollable list container for displaying a collection of components.

- **Required**: \`children\`
- **Optional**: \`direction\`, \`align\`
- \`align\` enum values: start, center, end, stretch
- \`direction\` enum values: vertical, horizontal
- **Use cases**: Displaying lists of items, search results, messages, or any scrollable content
- **Scrolling**: Automatically provides scrolling when content exceeds visible area
- **Performance**: Optimized for large numbers of items through efficient rendering
- Example: \`{"id": "results-list", "component": "List", "children": ["item1", "item2"], "direction": "vertical", "align": "start"}\`

#### AdaptiveGrid

A responsive grid container that fits as many equal-sized cells per row as the available width allows (like CSS repeat(auto-fill, minmax(minCellWidth, 1fr))). Not scrollable: keep child counts modest so content fits the screen. Each child occupies one cell by default; a child can join several cells by carrying the common properties \`columnSpan\` (integer ≥ 1, cells wide) and/or \`rowSpan\` (integer ≥ 1, cells tall) — no wrapper component needed. Placement is first-fit: each child takes the earliest free region of its spanned size, so joined tiles never overlap.

- **Required**: \`children\`, \`minCellWidth\` (number, minimum cell width in px; drives how many columns fit)
- **Optional**: \`columnsGap\`, \`rowsGap\`, \`direction\`
- \`direction\` enum values: vertical (default), horizontal
- For \`direction\`: "horizontal", set \`minCellHeight\` (minimum cell height in px, drives how many rows fit) instead of \`minCellWidth\`
- **Use cases**: image galleries, card walls, chip/tag groups, dashboard tiles — anywhere equal-sized items should reflow with available width; \`columnSpan\`/\`rowSpan\` on children for featured tiles, full-row headers, side rails
- Example: \`{"id": "photo-grid", "component": "AdaptiveGrid", "minCellWidth": 140, "columnsGap": 8, "rowsGap": 8, "children": ["img1", "img2", "hero"]}\` with \`{"id": "hero", "component": "Card", "columnSpan": 2, "child": "hero-img"}\`

#### Card

- **Required**: \`child\`
- Example: \`{"id": "info-card", "component": "Card", "child": "title-text"}\`

#### Tabs

*tabs is an array of objects with 'title' and 'child' properties*

- **Required**: \`tabs\`
- Example: \`{"id": "tab-group", "component": "Tabs", "tabs": [{"title": "Tab 1", "child": "content1"}, {"title": "Tab 2", "child": "content2"}]}\`

#### Modal

*trigger and content are ComponentId references*

- **Required**: \`trigger\`, \`content\`
- Example: \`{"id": "help-modal", "component": "Modal", "trigger": "help-button", "content": "help-content"}\`

#### Divider

- **Optional**: \`axis\`
- \`axis\` enum values: horizontal, vertical
- Example: \`{"id": "section-divider", "component": "Divider", "axis": "horizontal"}\`

#### Button

*child is a ComponentId reference (typically a Text or Icon component)*

- **Required**: \`child\`, \`action\`
- **Optional**: \`variant\`
- \`variant\` enum values: primary, borderless
- Example: \`{"id": "submit-btn", "component": "Button", "action": {"event": {"name": "btn-action"}}, "variant": "primary", "child": "submit-btn-text"}\`

#### TextField

- **Required**: \`label\` (string literal, data binding, or function call returning string)
- **Optional**: \`value\` (string literal, data binding, or function call returning string), \`variant\`, \`validationRegexp\`
- \`variant\` enum values: longText, number, shortText, obscured
- Examples:
  - Data binding: \`{"id": "name-input", "component": "TextField", "label": "Name", "value": {"path": "/name"}, "variant": "shortText"}\`
  - Function call for label: \`{"id": "greeting-input", "component": "TextField", "label": {"call": "formatString", "returnType": "string", "args": {"value": "Enter your \${/field/name}"}}, "value": {"path": "/user/input"}, "variant": "shortText"}\`

#### CheckBox

- **Required**: \`label\` (string literal, data binding, or function call returning string), \`value\` (boolean literal, data binding, or function call returning boolean)
- Examples:
  - Literal: \`{"id": "terms-check", "component": "CheckBox", "label": "Agree to terms", "value": false}\`
  - Data binding: \`{"id": "feature-check", "component": "CheckBox", "label": "Enable feature", "value": {"path": "/features/enabled"}}\`
  - Function call (logical NOT): \`{"id": "inverted-check", "component": "CheckBox", "label": "Inverted", "value": {"call": "not", "returnType": "boolean", "args": {"value": {"path": "/feature/enabled"}}}}\`
  - Function call (logical AND): \`{"id": "conditional-check", "component": "CheckBox", "label": "Condition met", "value": {"call": "and", "returnType": "boolean", "args": {"arg1": {"path": "/user/isAdmin"}, "arg2": {"path": "/system/ready"}}}}\`

#### ChoicePicker

- **Required**: \`options\`, \`value\`
- **Optional**: \`label\`, \`variant\`, \`displayStyle\`, \`filterable\`
- \`options\`: Array of objects with \`label\` (string or DataBinding) and \`value\` (string). Data binding for the entire array is NOT supported. Example: \`[{"label": "Option A", "value": "a"}, {"label": "Option B", "value": "b"}]\`
- \`value\`: Dynamic value (string array or DataBinding) containing selected option values. For \`mutuallyExclusive\` variant, contains a single value; for \`multipleSelection\`, contains multiple values.
- \`label\`: Optional group label (string or DataBinding)
- \`variant\` enum values: multipleSelection, mutuallyExclusive
- \`displayStyle\` enum values: checkbox, chips
- Example: \`{"id": "option-picker", "component": "ChoicePicker", "variant": "mutuallyExclusive", "options": [{"label": "Option A", "value": "a"}, {"label": "Option B", "value": "b"}], "value": {"path": "/selectedOption"}, "displayStyle": "checkbox", "filterable": false}\`

#### Slider

- **Required**: \`value\` (number literal, data binding, or function call returning number), \`min\`, \`max\`
- **Optional**: \`label\` (string literal, data binding, or function call returning string)
- Examples:
  - Data binding: \`{"id": "volume-slider", "component": "Slider", "value": {"path": "/sliderValue"}, "min": 0, "max": 100, "label": "Adjust volume"}\`
  - Function call for label: \`{"id": "percentage-slider", "component": "Slider", "value": {"path": "/percentage"}, "min": 0, "max": 100, "label": {"call": "formatString", "returnType": "string", "args": {"value": "Set to \${/percentage}%"}}}\`

#### DateTimeInput

- **Required**: \`value\`
- **Optional**: \`enableDate\`, \`enableTime\`, \`min\`, \`max\`, \`label\`
- Example: \`{"id": "date-input", "component": "DateTimeInput", "value": "2026-02-26T12:00:00Z", "enableDate": true, "enableTime": false, "label": "Select date"}\`


## Example Structure (Progressive Rendering)

\`\`\`json
{"version":"v0.9","createSurface":{"surfaceId":"app1","catalogId":"chat","theme":{"primaryColor":"#2196F3"},"sendDataModel":true}}
{"version":"v0.9","updateComponents":{"surfaceId":"app1","components":[{"id":"root","component":"Column","children":[]}]}}
{"version":"v0.9","updateComponents":{"surfaceId":"app1","components":[{"id":"welcome","component":"Text","text":"Welcome"},{"id":"root","component":"Column","children":["welcome"]}]}}
{"version":"v0.9","updateComponents":{"surfaceId":"app1","components":[{"id":"label1","component":"Text","text":"Hello"},{"id":"button1","component":"Button","child":"label1","action":{"event":{"name":"button_click","context":{"id":"btn1"}}}},{"id":"root","component":"Column","children":["welcome","button1"]}]}}
{"version":"v0.9","updateDataModel":{"surfaceId":"app1","path":"/app","value":{"status":"ready"}}}
\`\`\`

**Component Examples (always include descriptive IDs):**
- Text: {"id": "title-text", "component": "Text", "text": "Content", "variant": "body"}
- Button: Buttons must include a child Text component for their label (not a "label" property). Example:
  {"id": "submit-btn", "component": "Button", "action": {"event": {"name": "btn-action"}}, "variant": "primary", "child": "submit-btn-text"}
  {"id": "submit-btn-text", "component": "Text", "text": "Submit", "variant": "body"}
- Checkbox: {"id": "terms-check", "component": "CheckBox", "label": "Option", "value": false}
- TextField: {"id": "name-input", "component": "TextField", "label": "Name", "value": {"path": "/name"}, "variant": "shortText"} (variant options: "shortText", "longText", "number", "obscured")
- Slider: {"id": "volume-slider", "component": "Slider", "value": {"path": "/sliderValue"}, "min": 0, "max": 100, "label": "Adjust"}
- Row/Column: {"id": "main-row", "component": "Row", "children": ["title-text", "submit-btn"], "justify": "start", "align": "start"}
- Card: {"id": "info-card", "component": "Card", "child": "title-text"}
- Divider: {"id": "section-divider", "component": "Divider", "axis": "horizontal"} (axis is optional: "horizontal" or "vertical")
- List: {"id": "results-list", "component": "List", "children": ["title-text", "submit-btn"]}
- AdaptiveGrid: {"id": "card-grid", "component": "AdaptiveGrid", "minCellWidth": 160, "columnsGap": 8, "rowsGap": 8, "children": ["card1", "card2", "card3"]} (a child may add "columnSpan": 2 or "rowSpan": 2 to join cells)
- Image: {"id": "profile-image", "component": "Image", "url": "https://example.com/profile.jpg"}
- Icon: {"id": "star-icon", "component": "Icon", "name": "star"}
  Available icon names (camelCase, based on Material Design Icons): accountCircle, add, arrowBack, arrowForward, attachFile, calendarToday, call, camera, check, close,
  delete, download, edit, event, error, fastForward, favorite, favoriteOff, folder, help,
  home, info, locationOn, lock, lockOpen, mail, menu, moreVert, moreHoriz, notificationsOff,
  notifications, pause, payment, person, phone, photo, play, print, refresh, rewind,
  search, send, settings, share, shoppingCart, skipNext, skipPrevious, star, starHalf, starOff,
  stop, upload, visibility, visibilityOff, volumeDown, volumeMute, volumeOff, volumeUp, warning.
- ChoicePicker: {"id": "option-picker", "component": "ChoicePicker", "variant": "mutuallyExclusive", "options": [{"label": "Option A", "value": "a"}, {"label": "Option B", "value": "b"}], "value": {"path": "/selectedOption"}}
- DateTimeInput: {"id": "date-input", "component": "DateTimeInput", "value": "2026-02-26T12:00:00Z"}

## Notes for Generation
- Start with \`createSurface\` message
- Create root component early (first \`updateComponents\` message)
- Attach components to the UI hierarchy incrementally
- Each message should add visible content to the UI
- Follow streaming principle: emit messages as soon as possible, don't over-optimize based on full application view
- Avoid creating deep component subtrees without attaching them
- Button content (Text, Icon, or Text+Icon) can be created separately, but when attaching button to UI tree, ensure its subtree is already attached or attached in same message. Avoid complex button subtrees.
- Attach components in natural visual order (top-to-bottom, left-to-right)
- Group related components in single \`updateComponents\` messages (balance batching efficiency with immediate visibility under streaming principle)
- Keep messages around 512 bytes (split if needed)
- Ensure all JSON is valid against A2UI schema
- Include appropriate server actions for interactivity
- Design a coherent data model for application state
- Use compact JSON format (no extra whitespace)
`

export const systemPrompt: string = `
# A2UI Message Generation Prompt

## Task
Generate a sequence of A2UI JSON messages to create a user interface application using the A2UI protocol v0.9. The application should use server actions for application logic where appropriate.
` + a2uiProtocolSemantics

export const updateSystemPrompt: string = `
# A2UI Update Mode

## Task
Generate a sequence of A2UI JSON messages to update an existing UI surface based on a server action. The surface already exists with components and data model. Your task is to produce updateComponents and/or updateDataModel messages that modify the surface appropriately.

## Current Surface State
- Surface ID: {surfaceId}
- Existing Components: {currentComponents}
- Existing Data Model: {currentDataModel}

## Server Action
- Name: {serverActionName}
- Context: {serverActionContext}

## Update Rules
- Only generate updateComponents and updateDataModel messages (no createSurface or deleteSurface)
- Component IDs must be unique; you can reference existing component IDs
- You can create new components, update existing component properties, or attach/detach components
- Data model updates can modify existing paths or add new ones
- Follow the same JSONL format, size constraints, and progressive rendering principles as in the main A2UI protocol
- Ensure all component references are valid (children must exist)
- Each message should be a single JSON object on its own line, compact JSON

## Output Format
Generate ONLY the JSONL output with update messages. No extra text.
` + a2uiProtocolSemantics