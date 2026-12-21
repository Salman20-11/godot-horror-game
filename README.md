# Silent Echo

A first-person survival horror game built in Godot 4. The player explores a dark, abandoned city environment and must navigate safely while avoiding a blind monster that hunts using sound.

## Current progress

- [x] First-person player movement, camera look, and sprinting mechanics (`Player/MovementController.gd`, `Player/Sprint.gd`)
- [x] Abandoned city street 3D environment layout and lighting setup (`Levels/`)
- [x] Blind monster enemy scene with footstep audio cues (`Enemies/`, `monster_step.mp3`)
- [x] Basic sound-based monster detection (monster reacts to player movement audio, though pathfinding around narrow obstacles is still being refined)
- [ ] Complete main menu, pause screen, and game-over UI
- [ ] Collectible items, keycards, and level exit objective
- [ ] Additional sound traps and ambient horror audio effects

## Prototype screenshots

![Gameplay Screenshot 1](screenshots/screen1.png)
*The player exploring the dark abandoned city street environment in first-person view.*

![Gameplay Screenshot 2](screenshots/screen2.png)
*Encountering the blind monster while attempting to stay quiet and avoid detection.*

## How one feature works

**Feature:** Player Sprinting System  
**File path:** `Player/Sprint.gd` (working alongside `Player/MovementController.gd` and `Player/Player.tscn`)  
**Controlling logic:** Controlled by the `_physics_process(delta)` function and input checks (`Input.is_action_pressed("sprint")`) inside `Sprint.gd`.  

* **What triggers it:** Holding down the sprint key (`Shift`) while moving forward or sideways triggers the sprinting state.
* **How it works:** When triggered, the script increases the player's base movement speed multiplier in `MovementController.gd` (and drains stamina / increases footstep noise range if active). When the key is released, the speed smoothly returns to the normal walking value.
* **What the player sees:** The player moves noticeably faster across the street, allowing them to escape danger quickly at the cost of making louder footsteps that can alert the blind monster.
* **Predicted effect of one specific change:** If I increase the sprint speed multiplier by 50% (for example, from `1.5` to `2.25`), the player will easily outrun the monster in straight lines, which would lower tension and make stealth unnecessary unless I also increase the monster's hearing radius proportionally.

## Semester 2 roadmap

| Feature | Description | Priority |
| :--- | :--- | :--- |
| **Improved Monster AI & Navigation** | Add `NavigationRegion3D` baking so the blind monster smoothly navigates around parked cars, walls, and narrow alleys without getting stuck. | High |
| **Objective & Escape Loop** | Add 3 collectible keys/fuses across the city and a locked exit gate so the player has a clear win condition. | High |
| **UI & Game States** | Create a main menu, pause menu, stamina bar, and jump-scare/game-over screen when caught by the monster. | Medium |
| **Dynamic Sound Distractions** | Allow the player to pick up and throw bottles or rocks to create noise away from themselves and lure the monster away. | Medium |
| **Atmospheric Post-Processing** | Add volumetric fog, flashlight battery mechanics, and dynamic ambient audio to increase immersion. | Low |
<img width="1710" height="1107" alt="Screenshot 2026-12-21 at 19 32 21" src="https://github.com/user-attachments/assets/a0ff719f-c6a9-4843-8e11-275f020d91b7" />
<img width="1710" height="1107" alt="751447378-722e5e60-6939-4cff-88fc-fc753b330af3" src="https://github.com/user-attachments/assets/f86bf5a4-e2c2-41eb-aecb-f9c61a926c8a" />
