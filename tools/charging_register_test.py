"""Small synthetic cases. No CSV or network access required."""
import struct
import unittest
import zlib

import charging_register as reg


def sample(sid, evse="DE*ABC*E100*1", lat=53550000, maintenance=False):
    return sid, (lat, 9990000, "Testweg", 110, maintenance, "Hamburg",
                 ((reg.PLUGS[0], "11", evse),))


class RegisterTests(unittest.TestCase):
    def test_connector_power_alignment(self):
        plugs = f"{reg.PLUGS[2]}; {reg.PLUGS[3]}"
        self.assertEqual(reg.systems(plugs, "100; 50,5"), [(2, 1000), (3, 505)])
        self.assertEqual(reg.systems(plugs, "50"), [(2, 0), (3, 0)])
        self.assertEqual(reg.systems(reg.PLUGS[0], "11; 22"), [(0, 0)])
        self.assertEqual(reg.systems(f"{reg.PLUGS[0]}; {reg.PLUGS[0]}", "11; 22"), [(0, 0)])
        with self.assertRaises(ValueError):
            reg.systems("Nicht bekannt", "100")
        with self.assertRaises(ValueError):
            reg.systems(reg.PLUGS[0], "-10")

    def test_deduplicate_exclude_conflicts_and_wrong_positions(self):
        first = sample(1000001, maintenance=True)
        other = sample(1000002, evse="")
        rows = [first, other, first, sample(1000002, lat=53550500), sample(1000003, lat=12000000)]
        data, stats = reg.build(rows)
        self.assertEqual(stats["stations"], 1)
        self.assertEqual(stats["maintenance"], 1)
        self.assertEqual(stats["duplicates"], 1)
        self.assertEqual(stats["conflicts"], 1)
        self.assertEqual(stats["outside"], 1)
        self.assertEqual(stats["hamburg_ids"], 0)
        self.assertEqual(reg.build(reversed(rows))[0], data)
        self.assertEqual(reg.HEADER.unpack_from(data), (b"PCR1", reg.SNAPSHOT, 1, 1, 1))
        key, start, size = reg.CELL.unpack_from(data, reg.HEADER.size)
        self.assertEqual(key, 535099)
        block = zlib.decompress(data[start:])
        self.assertEqual(len(block), size)
        self.assertEqual(reg.STATION.unpack_from(block)[-1], 129)
        self.assertEqual(block[-3:], struct.pack("<BH", 0, 110))

    def test_evse_is_unique_and_not_a_list(self):
        _, stats = reg.build([sample(1000001), sample(1000002, evse="DEABCE1001")])
        self.assertEqual(stats["hamburg_ids"], 0)
        _, stats = reg.build([sample(1000001), sample(1000002, evse="DE*ABC*E2;DE*ABC*E3")])
        self.assertEqual(stats["hamburg_ids"], 1)
        _, stats = reg.build([sample(1000001, lat=52550000)])
        self.assertEqual(stats["hamburg_ids"], 0)


if __name__ == "__main__":
    unittest.main()
