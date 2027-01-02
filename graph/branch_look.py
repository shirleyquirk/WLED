"""Draws the same tree with three rules for what a branch takes from its parent at the fork, and measures the forks.

    python3 graph/branch_look.py graph/build/branches.json

To see them, put branch-look.html beside that file and serve the folder.

The angles and lengths are ones Benjamin chose in makeplants.py in shirleyquirk/tree_of_life, and the headings at each fork
follow metatree.py there: both children set off along the average of their two directions. Needs numpy."""
import json
import sys
from dataclasses import dataclass
from enum import Enum
from pathlib import Path

import numpy as np

from aesthetic import Curve, SamplePlaces, join_curvatures, join_headings

FORKS_DEEP = 8
FIRST_LENGTH = 100.0
WIDTH_PER_LEVEL = 1.7
POINTS_PER_LEVEL = 8
PLACES = SamplePlaces.gauss(16)


class Rule(Enum):
    DIRECTION = "direction"
    CURVATURE = "curvature"
    MAIN_LINE = "main line"


@dataclass(frozen=True)
class Shape:
    """Angles are away from the parent's direction. Each child's own angles are its parent's, scaled."""
    left_angle: float
    right_angle: float
    left_child_scales: tuple[float, float]
    right_child_scales: tuple[float, float]
    left_length: float
    right_length: float


@dataclass(frozen=True)
class Branch:
    curve: Curve
    start_width: float
    end_width: float
    children: tuple["Branch", ...]


@dataclass
class Failures:
    count: int = 0


SHAPES = [Shape(-26.2, 75.4, (0.708, 0.858), (0.738, 0.797), 0.83, 0.67),
          Shape(-29.4, 76.1, (0.732, 0.912), (1.226, 0.598), 0.82, 0.75),
          Shape(-32.0, 66.0, (0.75, 0.862), (1.05, 0.821), 0.79, 0.78)]


def grow(shape: Shape, rule: Rule, failures: Failures, start: complex, direction: float, length: float,
         left_angle: float, right_angle: float, depth: int, parent_curvature: float | None) -> tuple[Branch, ...]:
    if depth == FORKS_DEEP:
        return ()
    branches: list[Branch] = []
    leaving = direction + (left_angle + right_angle) / 2
    for angle, scales, length_scale, is_main in [
            (left_angle, shape.left_child_scales, shape.left_length, True),
            (right_angle, shape.right_child_scales, shape.right_length, False)]:
        child_left, child_right = left_angle * scales[0], right_angle * scales[1]
        child_length, child_direction = length * length_scale, direction + angle
        end = start + child_length * np.exp(1j * child_direction)
        arriving = child_direction + (child_left + child_right) / 2
        free = join_headings(start, end, leaving, arriving, PLACES)
        assert free is not None
        curve = free.curve
        end_curvature = float(curve.curvature(np.array([1.0]))[0])
        follows_parent = rule is Rule.CURVATURE or (rule is Rule.MAIN_LINE and is_main)
        if follows_parent and parent_curvature is not None:
            matched = join_curvatures(start, end, leaving, arriving, parent_curvature, end_curvature, PLACES)
            if matched is None:
                failures.count += 1
            else:
                curve = matched.curve
        levels_left = FORKS_DEEP - depth
        branches.append(Branch(curve, levels_left * WIDTH_PER_LEVEL, (levels_left - 1) * WIDTH_PER_LEVEL,
                               grow(shape, rule, failures, end, child_direction, child_length, child_left, child_right,
                                    depth + 1, end_curvature)))
    return tuple(branches)


def every_branch(branches: tuple[Branch, ...]) -> list[Branch]:
    return [found for branch in branches for found in [branch, *every_branch(branch.children)]]


def outline(branch: Branch) -> str:
    """The tapered branch as an SVG path."""
    count = POINTS_PER_LEVEL * round(branch.start_width / WIDTH_PER_LEVEL)
    points = branch.curve.points(count)
    fractions = np.linspace(0, 1, count + 1)
    half_widths = (branch.start_width + (branch.end_width - branch.start_width) * fractions) / 2
    sideways = 1j * np.exp(1j * branch.curve.heading(fractions)) * half_widths
    edge = np.concatenate([points + sideways, (points - sideways)[::-1]])
    return "M" + "L".join(f"{point.real:.2f} {point.imag:.2f}" for point in edge) + "Z"


def touching_fraction(one: Branch, other: Branch) -> float:
    """How far along the shorter child, as a fraction of its length, the two children first stop overlapping."""
    count = 400
    shorter, longer = sorted((one, other), key=lambda branch: branch.curve.length)
    fractions = np.linspace(0, 1, count + 1)
    gaps = np.abs(shorter.curve.points(count)[:, None] - longer.curve.points(count)[None, :])
    nearest = np.argmin(gaps, axis=1)

    def half_width(branch: Branch, at: np.ndarray) -> np.ndarray:
        return (branch.start_width + (branch.end_width - branch.start_width) * at) / 2

    clear = gaps[np.arange(count + 1), nearest] > half_width(shorter, fractions) + half_width(longer, fractions[nearest])
    return float(fractions[np.argmax(clear)]) if clear.any() else 1.0


def bend_jumps(branches: list[Branch]) -> list[float]:
    """At each fork, the change of curvature into each child, as degrees of extra swing over the child's length."""
    jumps = []
    for parent in branches:
        arriving = parent.curve.curvature(np.array([1.0]))[0]
        for child in parent.children:
            leaving = child.curve.curvature(np.array([0.0]))[0]
            jumps.append(float(np.degrees(abs(leaving - arriving) * child.curve.length)))
    return jumps


def swing(branch: Branch) -> float:
    """All the turning along the branch, left and right both counted as positive, in degrees."""
    headings = branch.curve.heading(np.linspace(0, 1, 201))
    return float(np.degrees(np.sum(np.abs(np.diff(headings)))))


def main(output: Path) -> None:
    drawn = []
    for shape_number, shape in enumerate(SHAPES):
        for rule in Rule:
            failures = Failures()
            trunks = grow(shape, rule, failures, 0j, -np.pi / 2, FIRST_LENGTH, np.radians(shape.left_angle),
                          np.radians(shape.right_angle), 0, None)
            branches = every_branch(trunks)
            forks = [branch.children for branch in branches if branch.children]
            touching = [touching_fraction(*fork) for fork in forks]
            jumps = bend_jumps(branches)
            print(f"shape {shape_number} {rule.value:10} branches {len(branches)} unsolved {failures.count}"
                  f" touching median {np.median(touching):.2f} bend jump median {np.median(jumps):.0f} degrees,"
                  f" biggest {max(jumps):.0f}; swing per branch {np.mean([swing(branch) for branch in branches]):.0f}")
            drawn.append({"shape": shape_number, "rule": rule.value, "touching": float(np.median(touching)),
                          "branches": [outline(branch) for branch in branches]})
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(drawn))


if __name__ == "__main__":
    main(Path(sys.argv[1]))
