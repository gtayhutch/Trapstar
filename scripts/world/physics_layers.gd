class_name PhysicsLayers
## Named 3D physics layers (Project Settings > Layer Names > 3D Physics).
## World: terrain, ground, buildings, props, metro. Player. NPCs: pedestrians and customers.
## Vehicles: traffic. Rays that look for the ground or a wall use WORLD only, so a passing
## car or person doesn't count as the floor.

const WORLD := 1
const PLAYER := 1 << 1
const NPCS := 1 << 2
const VEHICLES := 1 << 3
