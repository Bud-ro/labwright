# Labwright Project

This is a Dart package which can read and understand the project files that often accompany the `.vi`'s. The following are parsed and modeled:

| File Type  | Description |
|------------|-------------|
| `.lvproj`  | Main project description. Lists targets, the files each target lists, their dependencies, and build specifications (executables, installers, source distributions, packed libraries, zip files). |
| `.lvlib`   | Project library. Contains the name, path, and access scope of member `.vi`'s, controls, classes, and nested libraries, grouped in virtual folders. Each library has an icon and version. |
| `.lvclass` | A class. Like a library, but with class-specific settings. Also contains an embedded private data control (RSRC) and a connector pane for each member VI. |
| `.xctl`    | An XControl. Like a `.ctl` (customizes a control on the front panel), but is itself a library like a `.lvlib`. The named `.vi`'s draw the control and react to the user. |
| `.xnode`   | An XNode. Like an XControl, but for a node on the block diagram: is itself a library like a `.lvlib`. The named `.vi`'s define the node's appearance, terminals, and the code it expands into. |
| `.aliases` | Per-machine settings beside a project, mapping a target name to network address (e.g. `"My Computer = 192.168.56.1"`). |
| `.lvlps`   | Per-user settings beside a project, it remembers where the Project Explorer window sat on screen (quite literally four pixel coordinates) as well as sometimes where a build cache is. |

This is a relatively small surface with no binary parsing involved. If you need to understand the bytes in an embedded RSRC blob, then you should pass those bytes into `labwright_rsrc`'s native bindings.