# Run Designer

Design a level from a perfect run. You say *when* the player jumps, lands and
turns; the tool moves the blocks so that run happens exactly, tick for tick.

## Use

1. Enable the plugin (Project Settings > Plugins > Run Designer).
2. In a level with a `Player`, add a **PerfectRun** node. Press **Add Step**
   in its inspector for each block. Each step is a `RunStep` holding one
   `custom_ground` block.
3. Per step (Inspector):
   - **Air Time**: seconds in the air before landing on this block (step 1:
     the fall from the player's start position).
   - **Landing Spot**: where on the block the player lands (fraction of the
     outline, from the curve's first point). Or drag the cyan ring in the 2D
     view with the PerfectRun/step selected: the block slides under it.
   - **Ground Time**: seconds on the block before jumping. 0 = bunny hop.
   - **Turn Times**: turn presses, seconds after landing.
   - **Align To Arrival**: rotate the block with the incoming flight, keeping
     the angle it has when you switch this on.
4. Edit block shapes (and rotations) as usual. Positions belong to the run:
   every block after the one you changed is re-placed, and a block you drag
   by hand snaps back. Move the Player to move the whole run.

The 2D view shows the predicted run: flight arcs coloured by speed, landing
and jump times and speeds, turns. Problems show in red there and as warnings
on the step in the scene tree: a flight blocked by another block, a block
part sticking into the flight before the spot (common when a downslope is
steeper than the arriving arc), dying on a hazard. Orange = the flight
grazes something by a fraction of a pixel; give it room, the game may
disagree on such a touch.

## How exact is it

`run_simulator.gd` replays `movement.gd`, `collision_handler.gd` and
`follow_handler.gd` tick by tick (60 Hz, gravity, jump buffer, landing speed
from the surface tangent, speed decay, turns). If you change those scripts,
change the simulator too, then run:

    godot --headless --path . res://tests/run_replay_test.tscn
    RUN_MUTATE=1 godot --headless --path . res://tests/run_replay_test.tscn

It plays `scenes/run_demo.tscn` in the real game with the planned inputs and
compares every landing (block, tick, position, speed). Currently: same ticks,
under 0.1 px, under 0.01 px/s. `RUN_MUTATE=1` edits blocks first, re-places,
saves, reloads and replays. `RUN_LEVEL=res://...` replays another level.
