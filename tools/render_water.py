"""Draw the 3D water pictures used by the watch app. Needs numpy and pillow.

The surface is a small moving sea seen from slightly above. Its frames form a loop.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image

SIZE = 454
BODY_HEIGHT = 480  # A little taller than the screen, so a full glass has no gap.
FRAMES = 16
SURFACE = 52  # Rows from the far edge to the water line at the front.
EXTRA = 14  # Room for waves below the front water line.
SCALE = 3  # Drawn larger, then reduced, for smooth edges.
DEEP = np.array([4, 26, 62.0])
SHALLOW = np.array([30, 118, 178.0])


def waves(x, z, time):
    """Height and slopes of the sea. Every wave ends the loop where it started."""
    random = np.random.default_rng(7)
    height, slope_x, slope_z = np.zeros_like(x), np.zeros_like(x), np.zeros_like(x)
    for i in range(16):
        length = 200 * 0.8 ** i + 16
        angle = random.uniform(-1.2, 1.2) + (np.pi if i % 3 == 0 else 0)
        kx, kz = np.cos(angle) * 2 * np.pi / length, np.sin(angle) * 2 * np.pi / length
        phase = kx * x + kz * z - 2 * np.pi * (1 if i < 9 else 2) * time + random.uniform(0, 2 * np.pi)
        size = 0.0125 * length ** 1.02
        height += size * np.sin(phase)
        slope_x += size * kx * np.cos(phase)
        slope_z += size * kz * np.cos(phase)
    return height, slope_x, slope_z


def smooth(low, high, value):
    part = np.clip((value - low) / (high - low), 0, 1)
    return part * part * (3 - 2 * part)


def surface_frame(time):
    rows, columns = (SURFACE + EXTRA) * SCALE, SIZE * SCALE
    row, column = np.mgrid[0:rows, 0:columns] / SCALE
    # Farther water is packed into fewer rows and looks narrower, as in real perspective.
    near = 260.0
    horizon = -46.0
    middle = (column - SIZE / 2)

    def ground(r):
        distance = near * (SURFACE - horizon) / np.maximum(r - horizon, 1)
        return middle * distance / near, distance

    x, z = ground(np.clip(row, 0, SURFACE))
    for _ in range(4):
        height, _, _ = waves(x, z, time)
        x, z = ground(np.clip(row + height * 0.85 * near / z, 0, SURFACE))
    height, slope_x, slope_z = waves(x, z, time)

    normal = np.stack([-slope_x * 1.5, np.ones_like(x), -slope_z * 1.5], -1)
    normal /= np.linalg.norm(normal, axis=-1, keepdims=True)
    view = np.stack([-x, np.full_like(x, 130.0), -z], -1)
    view /= np.linalg.norm(view, axis=-1, keepdims=True)
    facing = np.clip((normal * view).sum(-1), 0, 1)
    mirror = 2 * facing[..., None] * normal - view
    fresnel = 0.03 + 0.97 * (1 - facing) ** 4

    # A dim room with one wide soft light and one small bright lamp.
    up = np.clip(mirror[..., 1], 0, 1)
    room = np.array([22, 62, 104.0]) + up[..., None] * np.array([120, 160, 185.0])

    def lamp(direction, sharpness):
        direction = np.array(direction) / np.linalg.norm(direction)
        return np.clip((mirror * direction).sum(-1), 0, 1) ** sharpness

    crest = smooth(-6, 9, height)[..., None]
    body = np.array([14, 78, 134.0]) * (1 - crest) + np.array([52, 156, 208.0]) * crest
    color = body * (1 - fresnel[..., None]) + room * fresnel[..., None]
    color += lamp([0.35, 0.55, 1], 26)[..., None] * np.array([70, 95, 110.0])
    color += lamp([-0.5, 0.75, 1], 220)[..., None] * np.array([210, 220, 225.0])

    front, _, _ = waves(middle[0:1], np.full((1, columns), near), time)
    line = SURFACE - front * 0.85
    back_z = np.full((1, columns), near * (SURFACE - horizon) / -horizon)
    back, _, _ = waves(middle[0:1] * back_z / near, back_z, time)
    top = 5 - back * 0.4
    # The bright edge where the water touches the glass.
    edge = np.exp(-((row - line + 1.2) / 1.1) ** 2)[..., None]
    color = color * (1 - 0.65 * edge) + np.array([190, 232, 250.0]) * 0.65 * edge
    far = smooth(20, 0, row - top)[..., None]
    color = color * (1 - 0.45 * far) + np.array([20, 74, 120.0]) * 0.45 * far
    alpha = smooth(-0.7, 0.7, row - top) * smooth(0.7, -0.7, row - line)
    return reduce(color, alpha)


def reduce(color, alpha):
    def shrink(values):
        return values.reshape(values.shape[0] // SCALE, SCALE, values.shape[1] // SCALE, SCALE, -1).mean((1, 3))

    covered = shrink(alpha[..., None])
    color = shrink(color * alpha[..., None]) / np.maximum(covered, 1e-6)
    return Image.fromarray(np.clip(np.concatenate([color, covered * 255], -1), 0, 255).astype(np.uint8), "RGBA")


def body_picture():
    y, x = np.mgrid[0:BODY_HEIGHT, 0:SIZE].astype(float)
    depth = y / SIZE
    color = DEEP + (SHALLOW - DEEP) * np.exp(-depth * 2.3)[..., None]
    # Soft beams of light that spread and fade on their way down.
    origin = 190.0
    fan = (x - origin) / (y + 260)
    beams = sum(np.sin(fan * f + p) * a for f, p, a in ((23, 0.4, 0.5), (41, 2.0, 0.32), (71, 4.1, 0.2)))
    beams = smooth(0.05, 1.0, beams) * np.exp(-depth * 2.6) * smooth(0, 0.05, depth)
    color += beams[..., None] * np.array([17, 31, 34.0])
    # The sides of a round bowl are darker than its middle.
    color *= (1 - 0.32 * np.abs(x / SIZE - 0.5)[..., None] ** 2 * 4)
    noise = np.random.default_rng(3).uniform(-1.5, 1.5, (BODY_HEIGHT, SIZE, 1))
    return Image.fromarray(np.clip(color + noise, 0, 255).astype(np.uint8), "RGB")


def main():
    folder = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent / "resources" / "water"
    folder.mkdir(parents=True, exist_ok=True)
    body_picture().save(folder / "body.png")
    lines = ['<drawables>', '    <bitmap id="WaterBody" filename="body.png" packingFormat="jpg"/>']
    for frame in range(FRAMES):
        surface_frame(frame / FRAMES).save(folder / f"surface{frame:02}.png")
        lines.append(f'    <bitmap id="Surface{frame:02}" filename="surface{frame:02}.png" packingFormat="png"/>')
    (folder / "water.xml").write_text("\n".join(lines + ["</drawables>", ""]), encoding="utf-8")


if __name__ == "__main__":
    main()
