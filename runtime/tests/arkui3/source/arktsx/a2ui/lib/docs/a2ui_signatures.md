# A2UI Component Signatures

This document lists the A2UI component properties that can be parsed to the corresponding Options class in the ArkTS implementation.
Only properties present in the Options class are included.

*Generated on 2026-02-25 19:20:04*

## Common Properties

All components inherit the following properties from `ComponentCommonOptions` and `CatalogComponentCommonOptions`:

| Property | Type | Description |
|----------|------|-------------|
| `id` | `string` | Required unique component identifier |
| `accessibility` | `AccessibilityAttributes` | Optional accessibility attributes (label, description) |
| `weight` | `number` | Optional relative weight within a Row or Column (similar to CSS flex-grow). May only be set when component is a direct descendant of a Row or Column. |

Note: Some properties present in the A2UI schema (e.g., `children`, `child`) are not listed here because they are handled differently in the ArkTS implementation (e.g., via content lambda). Only properties that are parsed into the Options class are shown.

## Text

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `text` | `DynamicString` | Yes | None |
| `variant` | `string (enum: h1, h2, h3, h4, h5, caption, body)` | No | A hint for the base text style. |

## Image

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `url` | `DynamicString` | Yes | None |
| `fit` | `string (enum: contain, cover, fill, none, scaleDown)` | No | Specifies how the image should be resized to fit its container. This corresponds to the CSS 'object-fit' property. |
| `variant` | `string (enum: icon, avatar, smallFeature, mediumFeature, largeFeature, header)` | No | A hint for the image size and style. |

## Icon

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `name` | `DynamicString` (predefined icon names or path) | Yes | The name of the icon to display. Predefined icon names include: accountCircle, add, arrowBack, arrowForward, attachFile, calendarToday, call, camera, check, close, delete, download, edit, event, error, fastForward, favorite, favoriteOff, folder, help, home, info, locationOn, lock, lockOpen, mail, menu, moreVert, moreHoriz, notificationsOff, notifications, pause, payment, person, phone, photo, play, print, refresh, rewind, search, send, settings, share, shoppingCart, skipNext, skipPrevious, star, starHalf, starOff, stop, upload, visibility, visibilityOff, volumeDown, volumeMute, volumeOff, volumeUp, warning. |

## Video

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `url` | `DynamicString` | Yes | None |

## AudioPlayer

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `url` | `DynamicString` | Yes | None |
| `description` | `DynamicString` | No | None |

## Row

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `justify` | `string (enum: center, end, spaceAround, spaceBetween, spaceEvenly, start, stretch)` | No | Defines the arrangement of children along the main axis (horizontally). Use 'spaceBetween' to push items to the edges, or 'start'/'end'/'center' to pack them together. |
| `align` | `string (enum: start, center, end, stretch)` | No | Defines the alignment of children along the cross axis (vertically). This is similar to the CSS 'align-items' property, but uses camelCase values (e.g., 'start'). |

## Column

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `justify` | `string (enum: start, center, end, spaceBetween, spaceAround, spaceEvenly, stretch)` | No | Defines the arrangement of children along the main axis (vertically). Use 'spaceBetween' to push items to the edges (e.g. header at top, footer at bottom), or 'start'/'end'/'center' to pack them together. |
| `align` | `string (enum: center, end, start, stretch)` | No | Defines the alignment of children along the cross axis (horizontally). This is similar to the CSS 'align-items' property. |

## List

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `direction` | `string (enum: vertical, horizontal)` | No | The direction in which the list items are laid out. |
| `align` | `string (enum: start, center, end, stretch)` | No | Defines the alignment of children along the cross axis. |

## Card

*No component-specific properties in Options class.*

## Tabs

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `tabs` | `array of object` | Yes | An array of objects, where each object defines a tab with a title and a child component. |

## Modal

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `trigger` | `ComponentId` | Yes | None |
| `content` | `ComponentId` | Yes | None |

## Divider

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `axis` | `string (enum: horizontal, vertical)` | No | The orientation of the divider. |

## Button

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `action` | `Action` | Yes | None |
| `variant` | `string (enum: primary, borderless)` | No | A hint for the button style. If omitted, a default button style is used. 'primary' indicates this is the main call-to-action button. 'borderless' means the button has no visual border or background, making its child content appear like a clickable link. |

## TextField

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `label` | `DynamicString` | Yes | None |
| `value` | `DynamicString` | No | None |
| `variant` | `string (enum: longText, number, shortText, obscured)` | No | The type of input field to display. |
| `validationRegexp` | `string` | No | A regular expression used for client-side validation of the input. |

## CheckBox

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `label` | `DynamicString` | Yes | None |
| `value` | `DynamicBoolean` | Yes | None |

## ChoicePicker

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `options` | `array of object` | Yes | The list of available options to choose from. |
| `value` | `DynamicStringList` | Yes | None |
| `variant` | `string (enum: multipleSelection, mutuallyExclusive)` | No | A hint for how the choice picker should be displayed and behave. |
| `displayStyle` | `string (enum: checkbox, chips)` | No | The display style of the component. |
| `filterable` | `boolean` | No | If true, displays a search input to filter the options. |

## Slider

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `value` | `DynamicNumber` | Yes | None |
| `min` | `number` | Yes | The minimum value of the slider. |
| `max` | `number` | Yes | The maximum value of the slider. |
| `label` | `DynamicString` | No | None |

## DateTimeInput

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `value` | `DynamicString` | Yes | None |
| `enableDate` | `boolean` | No | If true, allows the user to select a date. |
| `enableTime` | `boolean` | No | If true, allows the user to select a time. |
| `min` | `DynamicString` (date/time format) | No | The minimum allowed date/time in ISO 8601 format. |
| `max` | `DynamicString` (date/time format) | No | The maximum allowed date/time in ISO 8601 format. |
| `label` | `DynamicString` | No | None |
