# THE-GAME

A 3D tunnel-building puzzle. The play area is a cube made of small cells.
You start in the centre of the top face of a 24x24x24 cube and must dig a
tunnel to the bottom face, one 1x1x1 cube at a time. You stand inside the
tunnel yourself and can extend it at any wall. Later, several players will dig
crossing tunnels and block each other.

![Prototype screenshot](docs/screenshot.png)

## Run the prototype

You only need Godot. It's free, about 100 MB, and needs no installer.

1. Go to <https://godotengine.org/download> and download **Godot 4** for your
   computer. Pick the normal version, not the ".NET" one.
   - **Mac:** open the downloaded `.zip`, drag **Godot** into Applications,
     then open it. If macOS says it can't check the app, right-click it and
     choose **Open**.
   - **Windows:** unzip the download and double-click `Godot_v4...exe`.
2. Get this repository onto your computer. Easiest: on GitHub click the green
   **Code** button, then **Download ZIP**, and unzip it. (Or `git clone` it.)
3. In Godot's Project Manager click **Import**, select the `project.godot`
   file in the unzipped folder, then click **Import & Edit**.
   (If Godot offers to convert or upgrade the project, say yes.)
4. Press **F5** (Mac: **Cmd+B**), or click the ▶ play button in the top right.
   The game opens in a new window.

To stop the game, close its window or press **F8** in the editor.

The game opens maximized. Newer Godot versions (4.4 and later) may run it
inside the editor's **Game** tab instead. For a separate window, open the
Game tab's **⋮** menu and turn off embedding.

## Controls

**Space** switches between the two views. **H** hides the help in both.

### In the tunnel (main view)

| What | How |
| --- | --- |
| Look around | Drag with the mouse, two-finger scroll on a trackpad, or the **arrow keys** |
| Place a cube | Click a wall. The wall under the mouse is marked green. **Enter** does the same. |
| Walk | **W A S D**, relative to where you look (look down and press **W** to go down) |
| Climb up / down | **E** / **Q** (or Page Up / Page Down) |
| Zoom | Mouse wheel, or pinch on a trackpad |
| Undo last cube | **Backspace** |
| Restart | **R** |

You can click any wall you can see, also far away. To dig a straight shaft,
just keep clicking its end.

Wall colours: **gold** leads to the goal, **green** back to the start, **blue
and violet** are the sides, **dark red** is the edge of the play cube, where
you can't dig.

### Outside view

The orange dot shows where you are in the tunnel.

| What | How |
| --- | --- |
| Orbit the camera | Drag with the mouse, two-finger scroll, or the **arrow keys**. Right-drag always orbits. |
| Zoom | Mouse wheel, pinch, or **+** and **-** |
| Pick up the cube | Click it. It gets a white outline, and the mouse now moves it. |
| Slide it sideways | Drag while it is picked up, or **W A S D** |
| Move it up / down | **Shift** + drag, or **E** / **Q** |
| Let go | Click again (without dragging), or **Esc** |
| Place it | Double-click the cube, or **Enter** |
| Undo / restart | **Backspace** / **R** |
| View mode | **1** Overview, **2** Start, **3** Follow cube, **4** Through the start at 45° (default). **V** or **Tab** cycles. |

## How it plays

- Every piece is a single cube. It must share a side with your tunnel, and it
  may go **anywhere** along the tunnel, not only at the end.
- In the outside view the cube **sticks to your tunnel**: every move or drag
  jumps to the nearest spot where it fits.
- The gold goal face shows a **blue shadow** of the tunnel so far, and a white
  shadow of the next cube (outside view).
- You win as soon as the tunnel reaches the bottom (gold) face.

## Changing the setup

Open `scenes/main.tscn` in Godot and click the **Main** node. In the
Inspector on the right you can change **Grid Size**, the size of the play cube
in cells (default 24 x 24 x 24).

## Code layout

| File | What it does |
| --- | --- |
| `scripts/grid.gd` | The cube of cells and who owns each cell. |
| `scripts/player.gd` | A player's start cell, goal face and digging direction. |
| `scripts/game_state.gd` | The rules: valid placement, placing, undo, win check. No drawing. |
| `scripts/tunnel_camera.gd` | First-person camera in the tunnel (main view). |
| `scripts/orbit_camera.gd` | Orbit camera and its view modes (outside view). |
| `scripts/cell_mesh.gd` | Draws a group of cells as one solid shape (outside faces only). |
| `scripts/main.gd` | Builds the scene, reads keyboard and mouse, draws the HUD. |

The rules already store an owner for every cell and give each player their
own start and goal face, so multiplayer (crossing tunnels that block each
other) can be added on top without changing them.

## Tests

From the project folder, with Godot on your PATH:

```
godot --headless --import
godot --headless -s tests/test_rules.gd
godot --headless -s tests/smoke_test.gd
```

The first checks the rules, the second loads the real game and drives it with
key presses.
