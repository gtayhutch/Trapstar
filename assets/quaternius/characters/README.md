# Quaternius townspeople

From the [Ultimate Animated Character Pack](https://quaternius.com/packs/ultimatedanimatedcharacter.html)
by Quaternius (Nov 2019), released under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).
See `License.txt`.

Only the 13 everyday outfits are kept (casual, suit, worker, old-timer). The pack's glTF files
were repacked as binary `.glb` with no other changes. Each file carries the pack's 17 clips
(Walk, Idle, Run, SitDown, PickUp, Punch, ...).

`scripts/world/crowd_character.gd` merges each model's parts into one surface that uses
`crowd.gdshader`, so skin tone, shirt, pants and hair colors can be set per person. Scale x0.56
(about 1.75 m), model faces +Z.
