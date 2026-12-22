# Keep common and legacy root bindings. Only the active platform takes precedence.
if length != 1 or (.[0] | type) != "object" then error("Expected one Orca keybindings object")
else .[0] end
| (.platforms // {}) as $platforms
| ($platforms[$platform] // {}) as $active
| if (.version // 1) != 1 or ($platforms | type) != "object" or ($active | type) != "object"
    or ((.keybindings // {}) | type) != "object"
  then error("Unsupported Orca keybindings format")
  else .platforms = ($platforms + {($platform): ($active + $source[0].keybindings)})
  end
