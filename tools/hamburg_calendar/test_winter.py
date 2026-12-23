"""Offline checks. No external traffic or Slurm requests."""
import collections
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

if __package__:
    from . import winter as campaign
else:
    import winter as campaign


class CampaignTest(unittest.TestCase):
    def test_schedule(self):
        jobs = list(campaign.plan())
        self.assertEqual(len(jobs), len({j['slot'] for j in jobs}))
        self.assertEqual(collections.Counter(j['category'] for j in jobs), {
            'weekday': 40, 'weekend': 28, 'school_break': 15, 'eve': 8, 'holiday': 12})
        self.assertEqual({j['scheduled'][11:13] for j in jobs}, {f'{i:02}' for i in range(24)})
        self.assertTrue(all(b['epoch'] - a['epoch'] > 3600 for a, b in zip(jobs, jobs[1:])))
        self.assertTrue(all(j['school_break'] for j in jobs if j['public_holiday']))
        self.assertEqual(jobs[-1]['deadline'], '2027-01-17T21:30:00+01:00')

    def test_queue_and_run(self):
        with tempfile.TemporaryDirectory() as work:
            folder = Path(work)
            (folder / 'campaign').mkdir()
            (folder / 'campaign/run.sh').write_text('printf "%s %s" "$2" "$3" > "$1/check"\n')
            job = next(campaign.plan())
            with patch('subprocess.check_output', return_value='123;test\n') as sbatch, \
                    patch('time.time', return_value=job['epoch'] - 200), patch('time.sleep'):
                campaign.submit(folder, [job], 'test')
                campaign.submit(folder, [job], 'test')
                sbatch.assert_called_once()
                self.assertIn('--begin=2026-12-23T12:15:00', sbatch.call_args.args[0])
                self.assertIn('--deadline=2026-12-23T13:15:00', sbatch.call_args.args[0])
            started = campaign.datetime.fromtimestamp(job['epoch'] + 67, campaign.BERLIN)
            with patch.dict(os.environ, SLURM_JOB_ID='123'), patch.object(
                    campaign, 'now', return_value=started):
                self.assertEqual(campaign.worker(folder, job['slot']), 0)
                self.assertEqual((folder / 'results' / job['slot'] / 'check').read_text(),
                                 f"{job['epoch']} school_break")
                metadata = json.loads((folder / 'jobs' / (job['slot'] + '.json')).read_text())
                self.assertEqual(metadata['delay_s'], 67)
                self.assertEqual(metadata['status'], 'complete')

    def test_skip_late_job(self):
        with tempfile.TemporaryDirectory() as work:
            folder = Path(work)
            (folder / 'jobs').mkdir()
            job = next(campaign.plan())
            path = folder / 'jobs' / (job['slot'] + '.json')
            campaign.save(path, dict(job, id='123', status='queued'))
            late = campaign.datetime.fromtimestamp(job['epoch'] + 1801, campaign.BERLIN)
            with patch.dict(os.environ, SLURM_JOB_ID='123'), patch.object(
                    campaign, 'now', return_value=late):
                self.assertEqual(campaign.worker(folder, job['slot']), 1)
            self.assertEqual(json.loads(path.read_text())['status'], 'missed')


if __name__ == '__main__':
    unittest.main()
