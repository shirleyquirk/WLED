"""Curves whose bend is a formula of the distance along them, found from the points and headings at their two ends.

Points are complex numbers, angles are radians, and `fraction` runs from 0 at the start of a curve to 1 at its end.
"Turn" is curvature times the curve's length: how far the heading would swing if that curvature held all the way along.
Needs numpy."""
from dataclasses import dataclass
from typing import Callable

import numpy as np

Array = np.ndarray
TIGHTNESS = 1.0
HEADING_TOLERANCE = 1e-6
MOST_STEPS = 40


@dataclass(frozen=True)
class Curve:
    start: complex
    length: float
    heading: Callable[[Array], Array]
    curvature: Callable[[Array], Array]

    def points(self, count: int) -> Array:
        """`count` + 1 points, evenly spaced along the curve."""
        middles = (np.arange(count) + 0.5) / count
        steps = np.exp(1j * self.heading(middles)) * self.length / count
        return self.start + np.concatenate([[0], np.cumsum(steps)])


@dataclass(frozen=True)
class Solution:
    curve: Curve
    walks: int


@dataclass(frozen=True)
class SamplePlaces:
    """Where along a curve to look at its heading, and how much each look counts, to find where the curve ends."""
    fractions: Array
    weights: Array

    @staticmethod
    def gauss(count: int) -> "SamplePlaces":
        places, weights = np.polynomial.legendre.leggauss(count)
        return SamplePlaces((places + 1) / 2, weights / 2)


def turn_at(u: Array) -> Array:
    """The formula from prettypath1.py in shirleyquirk/tree_of_life."""
    return np.sign(u) * TIGHTNESS * np.sqrt(np.abs(u)) + 0.1 * u**3 + 0.9 * u


def turn_summed(u: Array) -> Array:
    """The integral of `turn_at` from 0 to u."""
    return TIGHTNESS * 2 / 3 * np.abs(u) ** 1.5 + 0.025 * u**4 + 0.45 * u**2


def wrapped(angle: float) -> float:
    return (angle + np.pi) % (2 * np.pi) - np.pi


def heading_change(u_start: float, u_end: float, fractions: Array) -> tuple[Array, Array, Array]:
    """How far the heading has swung at each fraction, and how that changes with u_start and with u_end."""
    span = u_end - u_start
    if abs(span) < 1e-6:
        span = 1e-6
    u = u_start + span * fractions
    summed = turn_summed(u) - turn_summed(u_start)
    change = summed / span
    by_start = (turn_at(u) * (1 - fractions) - turn_at(u_start)) / span + summed / span**2
    by_end = turn_at(u) * fractions / span - summed / span**2
    return change, by_start, by_end


def join_headings(start: complex, end: complex, start_heading: float, end_heading: float,
                  places: SamplePlaces) -> Solution | None:
    """The curve between two points with the given headings. Its curvature at each end is whatever makes that work."""
    chord = end - start
    leaving = wrapped(start_heading - np.angle(chord))
    arriving = wrapped(end_heading - np.angle(chord))

    def miss(u: Array) -> tuple[Array, Array, float]:
        change, by_start, by_end = heading_change(u[0], u[1], places.fractions)
        directions = np.exp(1j * change)
        reach = np.sum(places.weights * directions)
        reach_by = [np.sum(places.weights * 1j * directions * by) for by in (by_start, by_end)]
        whole, whole_by_start, whole_by_end = heading_change(u[0], u[1], np.array([1.0]))
        error = np.array([wrapped(np.angle(reach) + leaving), whole[0] - (arriving - leaving)])
        slopes = np.array([[(by / reach).imag for by in reach_by], [whole_by_start[0], whole_by_end[0]]])
        return error, slopes, abs(reach)

    u = np.array([-2 * leaving - arriving, leaving + 2 * arriving])
    found = newton(miss, u)
    if found is None:
        return None
    u, walks, reach = found
    length = abs(chord) / reach
    return Solution(Curve(start, length,
                          lambda f: start_heading + heading_change(u[0], u[1], f)[0],
                          lambda f: turn_at(u[0] + (u[1] - u[0]) * f) / length), walks)


def join_curvatures(start: complex, end: complex, start_heading: float, end_heading: float,
                    start_curvature: float, end_curvature: float, places: SamplePlaces) -> Solution | None:
    """The curve between two points with the given headings and curvatures. Its curvature is a cubic in the distance."""
    chord = end - start
    leaving = wrapped(start_heading - np.angle(chord))
    arriving = wrapped(end_heading - np.angle(chord))
    first, last = start_curvature * abs(chord), end_curvature * abs(chord)

    def swing(length: float, skew: float, f: Array) -> Array:
        even_bump = (arriving - leaving) - (first + last) / 2 * length
        return (length * (first * f + (last - first) * f**2 / 2)
                + even_bump * (3 * f**2 - 2 * f**3) + skew * (f * (1 - f))**2)

    def turn(length: float, skew: float, f: Array) -> Array:
        even_bump = (arriving - leaving) - (first + last) / 2 * length
        return length * (first + (last - first) * f) + 6 * even_bump * f * (1 - f) + 2 * skew * f * (1 - f) * (1 - 2 * f)

    def miss(unknowns: Array) -> tuple[Array, Array, float]:
        length, skew = unknowns
        f = places.fractions
        directions = np.exp(1j * (leaving + swing(length, skew, f)))
        by_length = first * f + (last - first) * f**2 / 2 - (first + last) / 2 * (3 * f**2 - 2 * f**3)
        reach = np.sum(places.weights * directions)
        reach_by_length = reach + length * np.sum(places.weights * 1j * directions * by_length)
        reach_by_skew = length * np.sum(places.weights * 1j * directions * (f * (1 - f))**2)
        error = length * reach - 1
        return (np.array([error.real, error.imag]),
                np.array([[reach_by_length.real, reach_by_skew.real], [reach_by_length.imag, reach_by_skew.imag]]), 1.0)

    found = newton(miss, np.array([1 + (leaving**2 + arriving**2) / 20, 0.0]))
    if found is None or found[0][0] <= 0:
        return None
    (length, skew), walks, _ = found
    real_length = length * abs(chord)
    return Solution(Curve(start, real_length,
                          lambda f: start_heading + swing(length, skew, f),
                          lambda f: turn(length, skew, f) / real_length), walks)


def newton(miss: Callable[[Array], tuple[Array, Array, float]], guess: Array) -> tuple[Array, int, float] | None:
    """Repeatedly step to where the slopes say the miss is zero, halving any step that makes the miss bigger.
    Also returns how many times the curve was walked. None if it gets stuck."""
    error, slopes, reach = miss(guess)
    walks = 1
    while np.max(np.abs(error)) > HEADING_TOLERANCE:
        if walks > MOST_STEPS or abs(np.linalg.det(slopes)) < 1e-12:
            return None
        step = np.linalg.solve(slopes, error)
        scale = 1.0
        while True:
            tried = guess - scale * step
            new_error, new_slopes, new_reach = miss(tried)
            walks += 1
            if np.max(np.abs(new_error)) < np.max(np.abs(error)):
                break
            scale /= 2
            if scale < 1e-3:
                return None
        guess, error, slopes, reach = tried, new_error, new_slopes, new_reach
    return guess, walks, reach
