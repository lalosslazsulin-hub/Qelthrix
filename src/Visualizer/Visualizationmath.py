{ 
  { 
import pandas
import numpy
import math
from typing import Iterable

Number = int | float


def add(left: Number, right: Number) -> Number:
    return left + right


def divide(left: Number, right: Number) -> float:
    if right == 0:
        raise ZeroDivisionError("Cannot divide by zero")
    return left / right


def less_than(left: Number, right: Number) -> bool:
    return left < right


def cosine_difference(value: Number, fps: Number) -> float:
    """Return cos(value) - fps / 2."""
    return math.cos(value) - fps / 2
    }
  }
