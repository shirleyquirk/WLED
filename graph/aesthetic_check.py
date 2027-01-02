"""How many walks along a curve it takes to join two points, and how far from the second point the curve then ends.

Distances are fractions of the gap between the points, and headings are measured from the line between them. Needs numpy."""
import numpy as np

from aesthetic import SamplePlaces, join_curvatures, join_headings

PAIRS = 300
FINE_STEPS = 2000


def report(name: str, walks: list[int], misses: list[float]) -> None:
    print(f"{name}: solved {len(walks)} of {PAIRS}, walks median {np.median(walks):.0f} most {max(walks)},"
          f" miss median {np.median(misses):.1e} worst {max(misses):.1e}")


def main() -> None:
    random = np.random.default_rng(1)
    for place_count in (6, 8, 16, 32):
        for widest in (60, 120, 170):
            walks, misses = [], []
            for leaving, arriving in np.radians(random.uniform(-widest, widest, (PAIRS, 2))):
                found = join_headings(0, 1, leaving, arriving, SamplePlaces.gauss(place_count))
                if found:
                    walks.append(found.walks)
                    misses.append(abs(found.curve.points(FINE_STEPS)[-1] - 1))
            report(f"headings up to {widest} degrees, {place_count} places", walks, misses)
    for widest, most_curvature in ((60, 4), (120, 8)):
        walks, misses = [], []
        for _ in range(PAIRS):
            leaving, arriving = np.radians(random.uniform(-widest, widest, 2))
            first, last = random.uniform(-most_curvature, most_curvature, 2)
            found = join_curvatures(0, 1, leaving, arriving, first, last, SamplePlaces.gauss(16))
            if found:
                walks.append(found.walks)
                misses.append(abs(found.curve.points(FINE_STEPS)[-1] - 1))
        report(f"headings up to {widest} degrees, curvatures up to {most_curvature}, 16 places", walks, misses)


if __name__ == "__main__":
    main()
