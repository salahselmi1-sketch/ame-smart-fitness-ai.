import math


def dround(x: float) -> float:
    """Dart's double.roundToDouble(): round half away from zero."""
    return math.copysign(math.floor(abs(x) + 0.5), x)


def round1(x: float) -> float:
    return dround(x * 10) / 10


def round0(x: float) -> float:
    return dround(x)


def r2(x: float) -> float:
    return dround(x * 100) / 100
