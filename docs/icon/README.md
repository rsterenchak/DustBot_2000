# App icon sources

The three SVGs here are the sources of the app icon in
`DustBot/DustBot/Assets.xcassets/AppIcon.appiconset/`. Each is the round robot
seen from above, on a 1024 square.

- `AppIcon.svg`: the default icon, the robot on a wood floor with a cleaned trail behind it. No transparency.
- `AppIcon-dark.svg`: the dark icon, the robot alone on a transparent background. iOS draws the dark background itself.
- `AppIcon-tinted.svg`: the tinted icon, the robot in greys on black. iOS applies the tint.

To change the icon, edit the SVGs, render each to a 1024 by 1024 PNG with the same
name, and replace the PNGs in the icon set. The default and tinted PNGs must have
no alpha channel.
