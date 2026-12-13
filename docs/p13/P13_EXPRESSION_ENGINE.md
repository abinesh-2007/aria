# ARIA P13 — Expression & Animation Engine (`P13_EXPRESSION_ENGINE.md`)

Implemented in [`ChoreographyEngine.cpp`](file:///a:/app/firmware/ARIA_Orbit_Companion/src/animation/ChoreographyEngine.cpp) and [`SentientRenderer.cpp`](file:///a:/app/firmware/ARIA_Orbit_Companion/src/character/SentientRenderer.cpp):

- **Time-Based & Non-Blocking**: Zero `delay()` calls inside animation evaluation; all keyframes, easing (`smoothstep01`, `dampCurve`, `springCurve`), and transitions (`580ms` standard / `220ms` reduced motion) evaluate against monotonic `millis()`.
- **Layered Pose Composition**: Base expression + intensity scaling + activity overlay (`listening`, `thinking`, `searching`, `talking`, `sleeping`) + audio amplitude mouth envelope + deterministic living idle (`gaze`, `curiosity`, `playful`, breathing, double/asymmetric blink, 55s drowsy->yawn->nap cycle) + cinematic sequence blending.
- **No Unapproved Mouth/Nose**: Mouth renders strictly during talking/speech/yawning/shocked/laughing frames (`mouth > 0.055`) and disappears cleanly afterward.
