# Interactive Behavior-Oriented Avatar Widget

## Overview

A shader-based avatar that can be controlled by an LLM orchestrator through
a2ui messages. The avatar renders in real-time via SKSL shaders with spring-
interpolated expression transitions, tear effects, and sequenced gestures.

## Architecture

```
Orchestrator (LLM) --a2ui JSONL--> AvatarWidget component
                                      |
                                 updateDataModel paths:
                                   /avatar/{id}/state
                                   /avatar/{id}/expression
                                   /avatar/{id}/gesture
                                      |
                                 AvatarBehaviorController
                                   state machine + gesture queue
                                      |
                                 AvatarShaderDriver
                                   spring interpolation -> uniform values
                                      |
                                 ShaderAvatarBuilder -> SKSL
                                      |
                                 ShaderCanvas (60fps GPU render)
```

## A2UI Integration (Chat Package)

The avatar is registered as a custom a2ui component `AvatarWidget` in the
chat package at `arktsx/chat/lib/components/avatar-widget.ets`.

### Creating the Avatar

The orchestrator includes an AvatarWidget in `updateComponents`:

```json
{
  "version": "v0.9",
  "updateComponents": {
    "surfaceId": "chat",
    "components": [{
      "id": "avatar1",
      "component": "AvatarWidget",
      "width": 220,
      "height": 220,
      "state": "idle",
      "expression": "neutral"
    }]
  }
}
```

### Controlling Behavior

The orchestrator drives the avatar through `updateDataModel`:

```json
{"version": "v0.9", "updateDataModel": {
  "surfaceId": "chat", "path": "/avatar/avatar1/state", "value": "listening"
}}
{"version": "v0.9", "updateDataModel": {
  "surfaceId": "chat", "path": "/avatar/avatar1/expression", "value": "smile"
}}
{"version": "v0.9", "updateDataModel": {
  "surfaceId": "chat", "path": "/avatar/avatar1/gesture", "value": "wave"
}}
```

### Behavior States

| State      | Description                           |
|------------|---------------------------------------|
| idle       | Gentle bob, occasional auto-gestures  |
| listening  | Attentive posture, head tilt, gaze    |
| thinking   | Gaze up/away, slower movements        |
| speaking   | Animated, mouth movement, gestures    |
| reacting   | Quick expression flash, high energy   |

### Expressions

| Expression | Description                              |
|------------|------------------------------------------|
| neutral    | Default resting face                     |
| smile      | Wide smile curve, soft eyes              |
| happy      | Open smile, raised brows, bright eyes    |
| cry        | Frown, tears, furrowed brows, squinted   |
| concerned  | Slight frown, raised inner brows         |
| surprised  | Wide eyes, raised brows, open mouth      |
| confident  | Slight smile, level brows, steady gaze   |
| confused   | Asymmetric brows, slight frown           |
| apologetic | Down-turned mouth, raised inner brows    |

### Gestures

| Gesture      | Duration | Description             |
|-------------|----------|-------------------------|
| wave         | 1200ms   | Hand wave animation     |
| nod          | 600ms    | Head nod                |
| shake        | 800ms    | Head shake              |
| hands_up     | 1000ms   | Both hands raised       |
| shrug        | 700ms    | Shrug animation         |
| somersault   | 1500ms   | Full somersault flip    |
| think_pose   | 2000ms   | Hand to chin pose       |

### Orchestrator Prompt Guidance

When explaining the avatar to the LLM orchestrator, include:

> You have an interactive avatar widget (AvatarWidget) available. It displays
> a cute animated robot character that reflects the emotional tone of your
> response. Place it in your UI with component "AvatarWidget".
>
> Control it via updateDataModel:
> - `/avatar/{id}/state` -- behavior: "idle", "listening", "thinking",
>   "speaking", "reacting"
> - `/avatar/{id}/expression` -- face: "neutral", "smile", "happy", "cry",
>   "concerned", "surprised", "confident", "confused", "apologetic"
> - `/avatar/{id}/gesture` -- action: "wave", "nod", "shake", "hands_up",
>   "shrug", "somersault". Cleared after one-shot trigger.
>
> Transitions are spring-animated. Set state to "speaking" when responding,
> "thinking" before reasoning, "listening" when awaiting input. Use "smile"
> for positive news, "concerned" for warnings, "cry" for empathy.

## Smarty Server Plugin

The avatar plugin at `smarty/src/smarty/plugins/avatar/` provides:

### LLM Tool: `avatar`

The orchestrator can call the `avatar` tool to display or update the avatar:

```
avatar(expression: "smile", state: "speaking", gesture: "wave")
```

### Slash Command: `/avatar`

Users can type directly:
```
/avatar smile          - show smile
/avatar cry            - show crying with tears
/avatar happy wave     - happy expression + wave gesture
/avatar neutral thinking  - neutral face + thinking state
/avatar                - show with default neutral expression
```

Arguments are parsed by type: any valid expression, state, or gesture keyword
is recognized regardless of order.

## Shader Uniforms

```
Base:
  iTime         float   elapsed seconds
  iResolution   float2  canvas size
  iHandsUp      float   0..1   hands raised (driven by gesture driver)
  iAction       float   0..1   body action intensity (driven by gesture driver)
  iSomersault   float   0..1   somersault flip (driven by gesture driver)
  iState        float   0..1   energy level (mapped from behavior state)
  iValence      float   0..1   positive vs negative posture

Expression:
  iMouthOpen    float   0..1    jaw opening
  iMouthWidth   float   -1..+1  smile(+) vs frown(-)
  iBrowHeight   float   0..1    eyebrow raise
  iBrowFurrow   float   0..1    inner brow squeeze
  iEyeOpenness  float   0..1    squint to wide
  iTearAmount   float   0..1    tear drop visibility

Gaze:
  iGazeX        float   -1..+1  look left/right
  iGazeY        float   -1..+1  look up/down

Speech:
  iAudioEnergy  float   0..1    audio level for reactive movement
```

## File Inventory

Core avatar system (arktsx/video/lib/shader-avatar/):
  builder.ets       - SKSL shader assembly from parts/behaviors/effects
  behaviors.ets     - Motion code: IDLE_PLAYING, IDLE_SIMPLE, LISTENING, THINKING, SPEAKING
  parts.ets         - SDF geometry: SpaceBackground, HeadCircle, EyesGaze, BodyRound, ArmsSimple...
                     (SpaceBackground = opaque deep-space fill, paints first, sets cov = 1.0;
                      skip it for a transparent background - alpha = part coverage)
  effects.ets       - Decorative overlays: GroundGlow, ParticleOrbit, HeadGlow, ProgressRing
  colors.ets        - Color schemes: ROBOT_BLUE, ICE_FROST, LAVA_RED, NEON_CYBER...
  mouth.ets         - Mouth SDF with smile/frown curve, jaw opening
  eyebrows.ets      - Eyebrow SDF with height and furrow control
  expressions.ets   - Expression enum + spring target values (including tear amount)
  states.ets        - Behavior state enum + per-state config (energy, valence, gaze policy)
  gestures.ets      - Gesture class + queued timeline (7 gestures with priority)
  driver.ets        - Per-frame spring-interpolated uniform mapping
  controller.ets    - State machine with gesture queue, auto-gesture scheduling

Chat integration (arktsx/chat/lib/components/):
  avatar-widget.ets - A2UI AvatarWidget component with data model polling

Demo (arktsx/demo/lib/tabs/):
  avatar-interactive.ets - Interactive demo with manual control buttons
