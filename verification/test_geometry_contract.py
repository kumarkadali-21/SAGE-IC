import unittest
from geometry_contract import validate_geometry

class GeometryContractTests(unittest.TestCase):
    def test_default_geometry(self): self.assertTrue(validate_geometry(128, 128)[0])
    def test_non_square_supported_geometry(self): self.assertTrue(validate_geometry(32, 16)[0])
    def test_odd_dimension_rejected(self): self.assertFalse(validate_geometry(31, 16)[0])
    def test_non_power_of_two_zone_rejected(self): self.assertFalse(validate_geometry(30, 18)[0])
    def test_too_small_rejected(self): self.assertFalse(validate_geometry(1, 8)[0])

if __name__ == "__main__": unittest.main(verbosity=2)
