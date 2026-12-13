# ARIA P13 — Complete Expression & Sequence Catalog (`P13_ANIMATION_CATALOG.md`)

Verified directly against [`A:\our ff\aria-sentient\renderer\catalog.ts`](file:///A:/our%20ff/aria-sentient/renderer/catalog.ts) and [`sequences.ts`](file:///A:/our%20ff/aria-sentient/renderer/sequences.ts):

- **76 Distinct Expressions** across 9 categories (`ExpressionCatalog.cpp`):
  - Positive (10): `neutral`, `happy`, `joyful`, `delighted`, `excited`, `cheerful`, `proud`, `satisfied`, `relieved`, `grateful`
  - Affection (7): `love`, `caring`, `affectionate`, `shy`, `blushing`, `romantic`, `empathetic`
  - Negative (8): `sad`, `crying`, `disappointed`, `lonely`, `heartbroken`, `worried`, `embarrassed`, `guilty`
  - Strong (8): `angry`, `annoyed`, `frustrated`, `jealous`, `shocked`, `scared`, `disgusted`, `panic`
  - Playful (8): `playful`, `mischievous`, `teasing`, `laughing`, `giggling`, `winking`, `silly`, `smug`
  - Intelligence (8): `thinking`, `deep_thinking`, `confused`, `curious`, `suspicious`, `focused`, `skeptical`, `realizing`
  - Physical (10): `blinking`, `sleepy`, `sleeping`, `yawning`, `waking_up`, `sneezing`, `stretching`, `dizzy`, `exhausted`, `bored`
  - Conversation (9): `listening`, `attentive_listening`, `speech_detected`, `processing`, `searching`, `talking`, `whispering`, `singing`, `interrupted`
  - Special (8): `celebration`, `birthday`, `greeting`, `goodbye`, `heart_burst`, `magical_wonder`, `dancing`, `surprised`
- **Legacy Compatibility Aliases**: `NORMAL`, `SURPRISE`, `SLEEP`, `BLINK`, `WINK`, `THINK`, `LISTEN`, `SPEAK`, `LAUGH`, `CRY`, `hug`->`affectionate`, `miss_you`->`lonely`.
- **13 Cinematic Sequences**: `birth_of_intelligence`, `neural_awakening`, `discovery`, `stardust_love`, `emotional_rain`, `dream_journey`, `joy_explosion`, `connection_ritual`, `farewell`, `birthday_celebration`, `surprise_reaction`, `wake_up_ritual`, `firefly_encounter`.
