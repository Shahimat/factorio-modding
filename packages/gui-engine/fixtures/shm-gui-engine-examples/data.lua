local STYLES = data.raw["gui-style"].default

STYLES["shm-gui-example-zero"] = {
  type = "label_style", parent = "label", font_color = {1, 0.2, 0.2},
}
STYLES["shm-gui-example-active"] = {
  type = "label_style", parent = "label", font_color = {0.2, 1, 0.2},
}
