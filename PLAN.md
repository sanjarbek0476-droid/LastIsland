# Last Island — Development Plan

## Target Specs
- **Engine**: Godot 4.8 (GDScript), Compatibility renderer (`gl_compatibility`)
- **Platform**: Android, landscape mode, target **30 FPS** on 3 GB RAM phones, APK < 200 MB
- **Visuals**: CC0 PBR textures (Poly Haven, max 1024px, ETC2/ASTC compressed), single `DirectionalLight3D`, sky ambient lighting, fog distance culling, `MultiMeshInstance3D` vegetation, LOD visibility ranges, **Low / Medium** quality toggle

## Milestones
1. **Step 1 — Core Movement & Island Sandbox (Current)**
   - Small 3D island with sand/grass/rock/bark CC0 PBR textures, ocean, LOD trees/rocks, and MultiMesh grass
   - Third-person `CharacterBody3D` controller with `SpringArm3D` camera
   - Multi-touch HUD: left virtual joystick, right camera swipe, Jump, Run toggle, Interact stub, FPS/Draw/RAM monitor, and Low/Medium preset toggle
   - Export and test `LastIsland-step1.apk` on target Android phone
2. **Step 2 — Resource Gathering & Survival Stats**
   - Health & Hunger bars with gradual hunger drain and starvation damage
   - Gatherable trees (wood), rocks (stone), and berry bushes/coconuts (food) via Interact button
3. **Step 3 — Crafting & Campfire**
   - Crafting menu for **Axe** (faster wood gathering), **Spear** (combat), and **Campfire** (placeable light/warmth + cooking)
4. **Step 4 — Day/Night Cycle & Wild Boars**
   - Smooth 24h sun/sky/fog cycle with ambient adjustment
   - Wild boar AI (wander, flee/charge, attack, drop food/resources when defeated with spear)
5. **Step 5 — Endgame Boat & Polish**
   - Craftable/buildable Escape Boat on the shore (wood + stone/rope)
   - Win screen, audio/SFX polish, final APK size & 30 FPS verification
