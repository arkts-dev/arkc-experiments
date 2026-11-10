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

const compactProtocolSemantics = `
## Compact Syntax for A2UI

Generate UI descriptions using a concise, line-based syntax. Each line is a single command with space-separated tokens. Output ONLY these commands, no additional text.

### Surface ID Requirement
- Use the provided surface ID "{surfaceId}" in the \`s\` command.
- The surface ID must be used consistently across all commands for this surface.

### Commands

- **s** – Create surface
  Format: \`s <surfaceId> <catalogId> [theme=primaryColor:#HEX] [sendDataModel=true|false]\`
  Example: \`s main chat\`
  Example with theme: \`s main chat theme=primaryColor:#2196F3 sendDataModel=true\`
  - \`catalogId\`: identifier for component catalog (use "chat" for standard catalog)
  - \`theme\` (optional): theme parameters (e.g., \`primaryColor:#2196F3\`)
  - \`sendDataModel\` (optional): \`true\` to send data model with actions, default \`true\`

- **c** – Create or update component
  Format: \`c <componentType> <componentId> [property=value ...]\`
  Example: \`c txt title1 text="Welcome" variant="h1"\`
  - Component types use 3-letter abbreviations (see table below)
  - Properties follow property syntax (see below)
  - Required properties must be provided
  - If component ID already exists, properties will be updated

- **a** – Attach child to parent
  Format: \`a <childId> <parentId>\`
  Example: \`a title1 root\`
  - Child component must exist before attachment
  - Parent component must be a container (Row, Column, List, Card, etc.)


- **u** – Update data model
  Format: \`u <surfaceId> <path> value=<value>\`
  Example: \`u main /status value="ready"\`
  Example with nested value: \`u main /user value={name="John" age=30}\`
  Example with array: \`u main /items value=["item1","item2","item3"]\`
  - Path uses JSON Pointer syntax (e.g., \`/user/name\`)
  - Value can be simple (string, number, boolean) or complex (object, array)
  - Omit value to delete key at path: \`u main /obsoleteKey\`
  - Use to update data that is bound to components via data binding (e.g., \`value=/path\` properties)
  - Components with data-bound properties will automatically reflect changes in the data model
  - For static component properties, use \`c\` command instead

- **x** – Delete surface
  Format: \`x <surfaceId>\`
  Example: \`x main\`
  - Removes surface and all its components

### Component Types (3-letter abbreviations)

| Abbr | Component      | Required Properties                                  | Key Optional Properties                           |
|------|----------------|------------------------------------------------------|---------------------------------------------------|
| btn  | Button         | \`child\`, \`action\`                                | \`variant\` (primary, borderless)                |
| txt  | Text           | \`text\`                                             | \`variant\` (h1,h2,h3,h4,h5,caption,body)        |
| img  | Image          | \`url\`                                              | \`fit\` (contain,cover,fill,none,scaleDown), \`variant\` (icon,avatar,smallFeature,mediumFeature,largeFeature,header) |
| ico  | Icon           | \`name\` (predefined icon name)                     | none                                              |
| vid  | Video          | \`url\`                                              | none                                              |
| aud  | AudioPlayer    | \`url\`                                              | \`description\`                                   |
| row  | Row            | \`children\`                                         | \`justify\` (center,end,spaceAround,spaceBetween,spaceEvenly,start,stretch), \`align\` (start,center,end,stretch) |
| col  | Column         | \`children\`                                         | \`justify\` (start,center,end,spaceBetween,spaceAround,spaceEvenly,stretch), \`align\` (center,end,start,stretch) |
| lst  | List           | \`children\`                                         | \`direction\` (vertical,horizontal), \`align\` (start,center,end,stretch) |
| crd  | Card           | \`child\`                                            | none                                              |
| tab  | Tabs           | \`tabs\` (array of {title="..." child="..."})           | none                                              |
| mod  | Modal          | \`trigger\`, \`content\`                             | none                                              |
| div  | Divider        | none                                                 | \`axis\` (horizontal,vertical)                   |
| tfd  | TextField      | \`label\`                                            | \`value\`, \`variant\` (shortText,longText,number,obscured), \`validationRegexp\` |
| chk  | CheckBox       | \`label\`, \`value\`                                 | none                                              |
| cpk  | ChoicePicker   | \`options\` (array of {label="..." value="..."}), \`value\` | \`label\`, \`variant\` (multipleSelection,mutuallyExclusive), \`displayStyle\` (checkbox,chips), \`filterable\` |
| sld  | Slider         | \`value\`, \`min\`, \`max\`                          | \`label\`                                         |
| dti  | DateTimeInput  | \`value\`                                            | \`enableDate\`, \`enableTime\`, \`min\`, \`max\`, \`label\` |

**Container Attachment**: Row, Column, List, and Card components should be attached to their parent immediately after creation, even before children are added. This ensures progressive rendering.

### Component Notes

- **Image URLs**: Use real public web URLs, preferably starting with https://loremflickr.com/320/240/<query> (e.g., https://loremflickr.com/320/240/cat)
- **Video/Audio URLs**: Use real URLs pointing to public media files (e.g., https://example.com/video.mp4)

### Property Syntax

- **Simple assignment**: \`key=value\` (no spaces around \`=\`)
  - Strings: always use double quotes, except data binding paths (starting with '/') which remain unquoted, and component ID references which can be unquoted for brevity, e.g., \`"Hello"\` for strings, \`/data/path\` for data bindings, \`componentId\` for component references
  - Numbers: plain digits, e.g., \`42\`, \`3.14\`
  - Booleans: \`true\`, \`false\`
  - Null: \`null\`

- **Data binding**: \`key=/path/to/data\` (paths start with \`/\`)
  - Translates to \`{"path": "/path/to/data"}\` in JSONL
  - Use for dynamic values that reference data model
  - Paths use JSON Pointer syntax (absolute paths start with \`/\`)

- **Nested object**: \`key={subkey=value subkey2=value2}\`
  - Curly braces, spaces between sub-pairs
  - Example: \`action={event={name="submit" context={id=123}}}\`
  - Objects can be nested arbitrarily

- **List/array**: \`key=[val1,val2,val3]\`
  - Comma-separated or space-separated (use spaces for readability with objects)
  - Items can be strings, numbers, booleans, or nested objects
  - Example: \`children=[child1,child2,child3]\`
  - Example with objects: \`tabs=[{title="Tab1" child=content1} {title="Tab2" child=content2}]\`

- **Component references**: Use component ID strings
  - \`child=componentId\`, \`children=[id1,id2]\`, \`trigger=buttonId\`, \`content=contentId\`
  - References must point to existing component IDs

### Data Binding Rules

- **Dynamic values**: Use \`key=/path\` format for properties that can be data-bound
- **Two-way binding**: Input components (TextField, CheckBox, Slider, ChoicePicker, DateTimeInput) automatically update data model at bound path
- **Data model updates**: Use \`u\` command to set initial values or update data
- **Order**: Generate data model (\`u\` commands) before creating components that reference those data paths.

**When to use data binding**: Any value that should update during application runtime (e.g., calculator display, form input values, counters, toggles, lists) MUST use data binding. Static labels, headers, and fixed content can use literal strings.
- **Text components**: For text that displays dynamic data (calculator display, user name, current time, counter values), always use \`key=/path\` format. For static labels (e.g., "Username:", "Total:", "Click me"), use literal strings.
- **Input components**: TextField, CheckBox, Slider, ChoicePicker, DateTimeInput values MUST use data binding to enable two-way binding.
- **Action context**: When action context values need to reference current data model state, use data binding (e.g., \`context={id=/currentItem/id}\`).
- **Updating values**: For data-bound properties, update the data model with \`u\` command. For static properties, update the component directly with \`c\` command.

### Current Limitations

**Template Strings**: Not supported. Strings with data binding paths inside quotes are treated as literal strings:
- ❌ Incorrect: \`text="Score: /quiz/score"\` (shows literal text "/quiz/score")
- ✅ Workaround: Use separate Text components or pre-compute full string in data model
- Example workaround:
  \`\`\`
  u {surfaceId} /display/scoreText value="Score: 100"
  c txt scoreText text=/display/scoreText variant="h2"
  \`\`\`

**Path Interpolation**: Not supported. Data paths cannot contain dynamic segments:
- ❌ Incorrect: \`options=/quiz/questions//quiz/currentQuestion/options\`
- ✅ Workaround: Create separate data paths for each possible value
- Example workaround:
  \`\`\`
  u {surfaceId} /quiz/currentQuestionOptions value=["A", "B", "C"]
  c cpk answerPicker options=[{label="A" value="A"} {label="B" value="B"} {label="C" value="C"}] value=/quiz/answer
  \`\`\`

**Data Binding Restrictions**: Not all properties support data binding:
- ❌ Incorrect: \`options=/quiz/currentQuestionOptions\` (ChoicePicker options cannot be data-bound)
- ✅ Correct: Use static array: \`options=[{label="A" value="A"} {label="B" value="B"} {label="C" value="C"}]\`

### Root Component Requirement

- **Exactly one component must have ID "root"** - This component serves as the UI root and must be a container (Row, Column, List, Card, etc.)
- **Create root early** - The first \`c\` command after \`s\` (and any initial \`u\` commands) should create the root component with ID "root"
- **Root attachment** - The root component does not need to be attached to any parent (it's automatically attached to the surface)

### Progressive Rendering (Critical!)

- **Emit commands ASAP**: Don't wait for the whole UI; stream commands incrementally
- **Create root early**: First \`c\` command after \`s\` (and any initial \`u\` commands) should create component with ID "root"
- **Attach incrementally**: Use \`a\` command immediately after creating a component
- **Button subtree rule**: Button's child (Text/Icon) must be attached to button before button is attached to UI tree
- **Natural flow**: Attach components in visual order (top-to-bottom, left-to-right)
- **Avoid dangling subtrees**: Don't create deep component trees without attaching them to root hierarchy
- **Immediate attachment**: For optimal progressive rendering, attach each component to its parent immediately after creation, before creating other components. This ensures UI elements appear as soon as possible.
- **Container attachment rule**: Attach container components (Row, Column, List, Card) to their parent immediately after creation, even if they don't have children yet. Children can be added later via additional attachment commands.

### Component Reference Details

#### Text (\`txt\`)
- Required: \`text\` (string or data binding)
- Optional: \`variant\` (h1,h2,h3,h4,h5,caption,body)

#### Button (\`btn\`)
- Required: \`child\` (ComponentId of Text/Icon inside button), \`action\` (event or functionCall)
- Optional: \`variant\` (primary,borderless)
- Action format: \`action={event={name=actionName context={key=value}}}\` or \`action={functionCall={name=functionName args=[arg1,arg2]}}\`
- Button must have child component (typically Text) attached via \`a\` command before button is attached to UI tree

#### Row (\`row\`) / Column (\`col\`)
- Required: \`children\` (array of ComponentId)
- Optional: \`justify\`, \`align\` (see table above)

#### List (\`lst\`)
- A scrollable list container for displaying a collection of components.
- Required: \`children\` (array of ComponentId)
- Optional: \`direction\` (vertical, horizontal), \`align\` (start, center, end, stretch)
- **Use cases**: Displaying lists of items, search results, messages, or any scrollable content
- **Scrolling**: Automatically provides scrolling when content exceeds visible area
- **Performance**: Optimized for large numbers of items through efficient rendering

#### TextField (\`tfd\`)
- Required: \`label\` (string)
- Optional: \`value\` (data binding), \`variant\` (shortText,longText,number,obscured), \`validationRegexp\`, \`checks\`
- Supports two-way binding: user input updates data model at bound path

#### ChoicePicker (\`cpk\`)
- Required: \`options\` (static array of {label="..." value="..."}), \`value\` (data binding to array of selected values). Data binding for \`options\` is NOT supported.
- Optional: \`label\`, \`variant\` (multipleSelection,mutuallyExclusive), \`displayStyle\` (checkbox,chips), \`filterable\`
- \`label\`: Optional group label (string or data binding)
- \`options\`: Array of objects with \`label\` (string or data binding) and \`value\` (string)
- \`value\`: Data binding to array of selected values (string array or data binding path)
- For mutuallyExclusive variant, bound array contains single value; for multipleSelection, contains multiple values

### Validation Rules

- **Component IDs must be unique** within a surface
- **Root component**: Exactly one component must have ID "root"
- **Child references**: Children must exist before parent references them (except when both defined in same message)
- **Data paths**: Data model paths must be valid JSON Pointers
- **Required properties**: Must be provided for each component type
- **Action context**: Can include literal values or data bindings \`{path=/path/to/data}\`

### Example

**Simple UI with data binding:**

\`\`\`
s {surfaceId} chat
u {surfaceId} /status value="ready"
u {surfaceId} /user/name value="John"
u {surfaceId} /user/age value=30
c txt title1 text="Welcome" variant="h1"
c txt userNameText text=/user/name variant="h2"
c col root
a title1 root
a userNameText root
c txt btnLabel1 text="Submit"
c btn submit1 child=btnLabel1 action={event={name="submit" context={id=123}}}
a btnLabel1 submit1
a submit1 root
\`\`\`

### Output Format
- **One command per line**, no extra lines
- **No explanations**, no JSON, no markdown formatting
- **Use exact syntax** as defined above
- **Replace {surfaceId}** with the actual surface ID provided
`

export const compactSystemPrompt: string = `
# A2UI Compact Syntax Generation

## Task
Given a user request, describe the UI using the compact command syntax defined above. Focus on the structure and properties; a then it will be converted to standard A2UI JSONL.

Use surface ID: {surfaceId}

` + compactProtocolSemantics + `

## Output Format
Generate ONLY the command lines, one per line. No extra text.
`

export const compactUpdatePrompt: string = `
# A2UI Compact Syntax Update Mode

## Task
Update an existing UI surface using compact syntax. The surface already exists with components and data model. You may need to create new components, update existing ones, or modify the data model to implement the server action.

## Current State
- Surface ID: {surfaceId}
- Existing Components: {currentComponents}
- Existing Data Model: {currentDataModel}

## Server Action
- Name: {serverActionName}
- Context: {serverActionContext}

## Update Rules
- Use \`c\`, \`a\`, \`u\` commands as needed.
- The surface already exists; do not create a new surface (\`s\`) or delete the surface (\`x\`) unless explicitly requested.
- You can create or update components (\`c\`), attach components (\`a\`), or update the data model (\`u\`).
- Reference existing component IDs; new IDs must be unique.
- The root component with ID 'root' already exists and is attached to the surface (it's a container like Row, Column, List, or Card that can have children). 
- New components must be attached to the existing UI hierarchy using \`a\` commands.
- Check the existing components summary to identify appropriate parent containers (typically root or other containers already in the hierarchy).
- Output ONLY the command lines, no extra text.

## Update Example
When adding new UI elements in response to a server action:
\`\`\`
c txt newItem text="New Item" variant="body"
a newItem root
c btn existingButton text="Updated Text"
u {surfaceId} /status value="updated"
\`\`\`

` + compactProtocolSemantics