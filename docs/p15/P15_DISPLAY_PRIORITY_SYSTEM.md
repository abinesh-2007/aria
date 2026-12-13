# P15 Display Priority System (`P15_DISPLAY_PRIORITY_SYSTEM.md`)

Authoritative arbitration order in `ARIA_Orbit_Companion.ino`:
1. **Active Valid Navigation** (`AUTO` or `NAVIGATION` mode): circular MiniMap / Google Maps Companion (`gNavVec.active || gBle.hasLegacyV2Frame()`).
2. **Explicit User Mode** (`FACE`, `MUSIC_DASHBOARD`, `MUSIC_COMPANION`, `BATTERY`, `CLOCK`).
3. **Active Voice Conversation** (in `AUTO` mode): `gVoiceLink.isRecording() || gVoiceLink.isPlaying() || gState.activityIdx > 0` renders the SENTIENT character so ARIA visibly listens, thinks, and speaks even while music is playing, then automatically restores the Music Dashboard when the turn ends.
4. **Active Music Playback** (`AUTO` mode): circular vinyl/marquee Music Dashboard.
5. **Temporary System Status** (`SYSTEM_STATUS` before `systemUntilMs`).
6. **Living SENTIENT Character** (idle, blinking, breathing, 55s drowsy->sleep->wake).
