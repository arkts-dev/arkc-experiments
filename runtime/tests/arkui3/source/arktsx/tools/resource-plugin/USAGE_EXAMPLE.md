# Resource Plugin Usage Example

This example demonstrates how to use the resource plugin in an ArkUI3 application.

## 1. Resource Files

Create your resource files in the following structure:

```
resources/
├── strings/
│   ├── default.json       # Default locale (fallback)
│   └── en-US.json         # English (US)
└── values/
    └── colors.json        # Color definitions
```

### Example resource files

**resources/strings/default.json:**
```json
{
    "appName": "Koala UI",
    "greeting": "Hello World!",
    "extra": "Мое увожение!"
}
```

**resources/strings/en-US.json:**
```json
{
    "appName": "Koala UI",
    "greeting": "Hello World!"
}
```

**resources/values/colors.json:**
```json
{
    "primary": "#FF6200",
    "secondary": "#0066FF",
    "background": "#FFFFFF",
    "text": "#333333"
}
```

## 2. Generate Resources

Run the resource plugin:

```bash
# From project root
cd arktsx/demo
node ../tools/resource-plugin/dist/cli.js -i resources -o lib/generated -l default --locales default,en-US
```

Or add to your package.json scripts:

```json
{
  "scripts": {
    "generate:resources": "node ../tools/resource-plugin/dist/cli.js -i resources -o lib/generated -l default --locales default,en-US",
    "precompile": "npm run generate:resources"
  }
}
```

## 3. Using Generated Resources in ArkTS

The plugin generates type-safe resource accessors following the `res.type.name` pattern:

```typescript
import { res } from 'lib/generated/resources'
import { memo } from 'arkui.incremental.runtime.annotations'

@memo
export class MyComponent {
    build() {
        return Column() {
            // String resources
            Text(res.string.appName)
                .fontSize(24)
                .fontWeight(FontWeight.Bold)

            Text(res.string.greeting)
                .fontSize(16)

            Text(res.string.extra)
                .fontSize(14)

            // Color resources
            Text("Primary Color")
                .fontColor(res.color.primary)

            // Layout with spacing
            Column() {
                Text("Content")
            }
            .backgroundColor(res.color.background)
            .padding({
                left: 16,
                right: 16,
                top: 16,
                bottom: 16
            })
        }
    }
}
```

## 4. Complete Example Component

Here's a complete example showing various resource types:

```typescript
import { res } from 'lib/generated/resources'
import { memo } from 'arkui.incremental.runtime.annotations'
import { Column, Text, Button, Row } from 'arktsx.framework'

@memo
export class ResourceExample {
    build() {
        return Column() {
            // Header with app name
            Text(res.string.appName)
                .fontSize(32)
                .fontWeight(FontWeight.Bold)
                .fontColor(res.color.primary)
                .margin({ bottom: 16 })

            // Greeting message
            Text(res.string.greeting)
                .fontSize(18)
                .fontColor(res.color.text)
                .margin({ bottom: 24 })

            // Button row
            Row() {
                Button("Submit")
                    .backgroundColor(res.color.primary)

                Button("Cancel")
                    .backgroundColor(res.color.secondary)
            }
            .justifyContent(FlexAlign.SpaceEvenly)
            .width('100%')
        }
        .width('100%')
        .height('100%')
        .backgroundColor(res.color.background)
        .padding(24)
    }
}
```

## 5. Benefits of Generated Resources

### Type Safety
The generated code provides compile-time type checking:

```typescript
// ✅ Type-safe - will be caught by compiler
const wrong = res.string.nonExistentKey // Error!

// ✅ Autocomplete support in IDE
res.string.  // IDE will show: appName, greeting, extra
```

### Refactoring Safety
If you rename or remove a resource key, the compiler will catch all usages:

```json
// Before: resources/strings/default.json
{
    "appName": "Koala UI"
}

// After: resources/strings/default.json
{
    "applicationName": "Koala UI"  // Key changed
}
```

Now `res.string.appName` will cause a compilation error, forcing you to update all usages to `res.string.applicationName`.

### Zero Runtime Overhead
All resource values are compile-time constants:

```typescript
static get appName(): string {
    return "Koala UI"  // Direct string literal, no lookup
}
```

## 6. Advanced Usage

### Nested Resource Keys

The plugin flattens nested object keys:

**resources/strings/default.json:**
```json
{
    "ui": {
        "buttons": {
            "submit": "Submit",
            "cancel": "Cancel"
        }
    }
}
```

**Generated accessor:**
```typescript
res.string.uiButtonsSubmit  // "Submit"
res.string.uiButtonsCancel  // "Cancel"
```

### Special Characters in Keys

Special characters are converted to camelCase:

```json
{
    "background_color": "#FFFFFF",
    "max-width": "100%"
}
```

**Generated accessor:**
```typescript
res.color.backgroundColor  // "#FFFFFF"
res.dimens.maxWidth        // "100%"
```

## 7. Build Integration

Add resource generation to your build process:

```json
{
  "scripts": {
    "clean": "rimraf lib build",
    "generate:resources": "node ../tools/resource-plugin/dist/cli.js -i resources -o lib/generated -l default --locales default,en-US",
    "compile": "arkts build",
    "build": "npm run clean && npm run generate:resources && npm run compile"
  }
}
```

Now every build will automatically generate up-to-date resource accessors.

## 8. Testing

The plugin has been tested with the existing demo resources:

**Test Command:**
```bash
cd arktsx/demo
node ../tools/resource-plugin/dist/cli.js -i resources -o lib/generated -l default --locales default,en-US
```

**Generated Files:**
- `lib/generated/resources.ets` - ArkTS resource access code
- `lib/generated/resources.d.ts` - TypeScript definitions

**Verification:**
```typescript
// Test in your component
import { res } from 'lib/generated/resources'

console.log(res.string.appName)    // "Koala UI"
console.log(res.string.greeting)   // "Hello World!"
console.log(res.string.extra)      // "Мое увожение!"
```

The resource plugin is now ready for use in your ArkUI3 applications!