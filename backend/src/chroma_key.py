from pathlib import Path

import numpy as np
from PIL import Image


def _sample_key_color(
    data: np.ndarray,
    sample_points: list[tuple[int, int]],
) -> tuple[int, int, int]:
    """Average the RGB values at the given (x, y) pixel coordinates."""
    h, w = data.shape[:2]
    colors = [
        data[y, x, :3].astype(np.int32)
        for x, y in sample_points
        if 0 <= x < w and 0 <= y < h
    ]
    if not colors:
        return (0, 255, 0)
    mean = np.mean(colors, axis=0)
    return (int(mean[0]), int(mean[1]), int(mean[2]))


def apply_chroma_key(
    image_path: str,
    sample_points: list[tuple[int, int]],
    threshold: float = 30.0,
) -> str:
    """
    Remove background pixels whose Chebyshev distance from the sampled key color
    is within `threshold`.  The key color is derived by averaging the image's RGB
    values at `sample_points` (x, y) coordinates.

    Each channel difference is computed independently; a pixel is removed when ALL
    three channel differences are ≤ threshold (max-channel distance ≤ threshold).

    Saves the result as an RGBA PNG (same path with .png extension).
    Returns the output path.
    """
    img  = Image.open(image_path).convert("RGBA")
    data = np.array(img)

    kr, kg, kb = _sample_key_color(data, sample_points)

    diff_r = np.abs(data[:, :, 0].astype(np.int32) - kr)
    diff_g = np.abs(data[:, :, 1].astype(np.int32) - kg)
    diff_b = np.abs(data[:, :, 2].astype(np.int32) - kb)

    mask = (diff_r <= threshold) & (diff_g <= threshold) & (diff_b <= threshold)
    data[mask, 3] = 0

    out      = Image.fromarray(data, "RGBA")
    out_path = Path(image_path).with_suffix(".png")
    out.save(str(out_path))
    return str(out_path)


def apply_chroma_key_auto(
    image_path: str,
    sample_points: list[tuple[int, int]],
    threshold: float,
    target_min: "float | None" = None,
    target_max: "float | None" = None,
    max_iterations: int = 30,
    layer_name: str = "",
    log_fn=None,
) -> "tuple[str, float, float]":
    """
    Apply chroma key with optional auto-threshold adjustment.

    Loads the image once, samples the key color once, then iterates:
      - If removed% < target_min → threshold += 1
      - If removed% > target_max → threshold -= 1
      - Otherwise (or if both targets are None) → done

    Returns (output_path, final_threshold, removal_pct).
    """
    if log_fn is None:
        log_fn = print

    img   = Image.open(image_path).convert("RGBA")
    data  = np.array(img)
    total = data.shape[0] * data.shape[1]

    kr, kg, kb = _sample_key_color(data, sample_points)

    current     = float(threshold)
    removal_pct = 0.0
    mask        = None

    for _ in range(max_iterations):
        diff_r = np.abs(data[:, :, 0].astype(np.int32) - kr)
        diff_g = np.abs(data[:, :, 1].astype(np.int32) - kg)
        diff_b = np.abs(data[:, :, 2].astype(np.int32) - kb)
        mask        = (diff_r <= current) & (diff_g <= current) & (diff_b <= current)
        removal_pct = float(mask.sum()) / total * 100.0

        if target_min is None and target_max is None:
            break

        prev = current
        if target_min is not None and removal_pct < target_min:
            current = min(current + 1.0, 255.0)
        elif target_max is not None and removal_pct > target_max:
            current = max(current - 1.0, 0.0)
        else:
            break

        if current == prev:
            break

        log_fn(
            f"[ChromaKey] {layer_name}: threshold adjusted from "
            f"{int(prev)} to {int(current)} (removed: {removal_pct:.1f}%)"
        )

    result = data.copy()
    if mask is not None:
        result[mask, 3] = 0
    out      = Image.fromarray(result, "RGBA")
    out_path = str(Path(image_path).with_suffix(".png"))
    out.save(out_path)
    return out_path, current, removal_pct


def composite_over_base(fg_path: str, base_path: str, output_path: str) -> str:
    """
    Paste a background-removed RGBA image over base_path and save to output_path.
    If the foreground size differs from the base, it is scaled to match.
    Returns output_path.
    """
    base = Image.open(base_path).convert("RGBA")
    fg   = Image.open(fg_path).convert("RGBA")
    if fg.size != base.size:
        fg = fg.resize(base.size, Image.LANCZOS)
    base.paste(fg, (0, 0), fg)
    base.save(output_path)
    return output_path
