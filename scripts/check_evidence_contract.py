"""Offline source-level sanity checks. Not a substitute for Swift or PostgreSQL execution."""
from pathlib import Path
import re
import unittest
ROOT=Path(__file__).resolve().parent.parent

class Contract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.swift=(ROOT/'Knomi1/DemoEvidence.swift').read_text()
        cls.sql=(ROOT/'supabase/migrations/202612280001_demo_evidence.sql').read_text()
        cls.cloud=(ROOT/'Knomi1/CloudStore.swift').read_text()
        cls.results=(ROOT/'Knomi1/SarahResults.swift').read_text()
    def test_serializer_rpc_field_names_match(self):
        block=self.swift.split('enum BuildError')[0]
        fields=set(re.findall(r'^  let (\w+):',block,re.M))
        allow=re.search(r"where k not in \((.*?)\)\) then",self.sql,re.S).group(1)
        allowed=set(re.findall(r"'(\w+)'",allow))
        self.assertEqual(fields,allowed)
        self.assertNotIn('owner_id',fields)
        self.assertNotIn('recorded_at',fields)
    def test_cloud_uses_actual_rpc_name_and_arguments(self):
        self.assertIn('/rest/v1/rpc/knomi_demo_record_evidence',self.cloud)
        self.assertIn('knomi_demo_record_evidence(p_patient text,p_rows jsonb)',self.sql)
        self.assertIn('"p_patient": p.person.code',self.swift)
        self.assertIn('"p_rows":',self.swift)
    def test_fixture_labels_never_claim_real_clinician_authority(self):
        self.assertIn('"fixture_reviewed"',self.swift)
        self.assertNotIn('"confirmed"',self.swift)
        self.assertIn("('fixture_reviewed','patient_reported','excluded')",self.sql)
    def test_results_and_cloud_share_builder(self):
        self.assertIn('DemoEvidence.resultRows(for: patient)',self.results)
        self.assertIn('DemoEvidence.requestBody(for: p)',self.cloud)
        self.assertIn('("HbA1c", "%", 5.9, nil)',self.swift)
    def test_ledger_only_migration(self):
        modified=set(re.findall(r'(?:create|alter) table public\.(\w+)',self.sql,re.I))
        self.assertEqual(modified,{'knomi_demo_evidence','knomi_demo_evidence_outbox'})
        self.assertNotRegex(self.sql,r'(?i)\b(?:drop|truncate)\s+table')
        self.assertIn('enable row level security',self.sql)
        self.assertIn('security definer set search_path',self.sql)
    def test_cutoff_is_explicit_in_read_contract(self):
        self.assertIn('e.recorded_at <= p_received_cutoff',self.sql)
        self.assertIn('e.demo_known_at <= p_demo_cutoff',self.sql)
        self.assertIn('chosen.effective_at <= p_effective_cutoff',self.sql)

if __name__=='__main__': unittest.main(verbosity=2)
