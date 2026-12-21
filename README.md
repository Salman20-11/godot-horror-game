<img width="1710" height="1107" alt="Screenshot 2026-12-21 at 19 32 21" src="https://github.com/user-attachments/assets/ac253fed-74d5-4d58-af96-6d73c49062d2" /><img width="1710" height="1107" alt="Screenshot 2026-12-21 at 19 32 56" src="https://github.com/user-attachments/assets/722e5e60-6939-4cff-88fc-fc753b330af3" /># [Название твоей игры, например: Blind Stalker]

## Game concept
**[Название игры]** is a 3D first-person survival horror game. The player explores a dark, eerie map and must survive and escape while hiding from a blind monster that hunts using sound and proximity.

## Current progress
- [x] Dark atmospheric map layout and basic environment geometry.
- [x] First-person player movement (walking, sprinting, and camera look).
- [x] Blind monster AI that patrols and reacts to the player (patrolling and basic chasing work, though navigation around corners still needs improvement).
- [ ] Sound-based detection mechanics (footstep noise attracting the monster).
- [ ] Win condition (exit door / escape trigger) and game-over screen.
- [ ] Performance and FPS optimization for smoother gameplay on low-end devices.

## Prototype screenshots

![Gameplay Screenshot 1](screenshots/screen1.png)
*The player exploring the dark environment of the updated map.*

![Gameplay Screenshot 2](screenshots/screen2.png)
*Encountering the blind monster while trying to stay hidden and survive.*

## How one feature works
* **File path:** `[например: scripts/MonsterAI.gd или Assets/Scripts/EnemyAI.cs]`
* **Function / Component:** `[например: _physics_process() или Update()]`
* **How it works:** When the game runs, the script continuously checks the distance between the monster and the player (or detects movement triggers). If the player gets too close or enters the detection radius, the monster switches from its idle/patrol state to chasing the player's position. The player sees the monster turn toward them and start moving aggressively in their direction.
* **Predicted change:** If I increase the detection radius variable by 50%, the monster will notice the player much earlier from across the map, making it significantly harder to sneak past and forcing the player to move slower.

## Semester 2 roadmap

| Feature | Description | Priority |
| :--- | :--- | :--- |
| Smarter Monster Pathfinding | Improve navigation mesh and obstacle avoidance so the blind monster does not get stuck on walls or corners. | High |
| FPS & Performance Optimization | Optimize lighting, shadows, and 3D models to fix frame drops experienced in the current prototype. | High |
| Sound Detection System | Make the blind monster react specifically to player footsteps and dropped objects rather than just distance. | High |
| Escape & Win Condition | Add a locked exit door and keys across the map so the player has a clear goal to win the game. | Medium |
| Sound Effects & UI | Add heartbeats, monster breathing, footsteps, and a proper main menu / game-over screen. | Low |
