import importlib.util
from pathlib import Path
import unittest

source = Path(__file__).resolve().parents[2] / 'templates/system-test/scripts/schema-readiness.py'
spec = importlib.util.spec_from_file_location('readiness', source)
readiness = importlib.util.module_from_spec(spec)
spec.loader.exec_module(readiness)


class Cursor:
    def __init__(self, client): self.client = client
    def __enter__(self): return self
    def __exit__(self, *_): pass
    def execute(self, sql, params):
        if not sql.startswith('SELECT '): raise AssertionError('write attempted')
        self.client.queries.append((sql, params))
        self.rows = self.client.columns if 'information_schema.columns' in sql.lower() else self.client.indexes
    def fetchall(self): return self.rows


class Client:
    def __init__(self, columns=(), indexes=()):
        self.columns = columns; self.indexes = indexes; self.queries = []; self.closed = False
    def cursor(self): return Cursor(self)
    def close(self): self.closed = True


def item(engine='mysql', **extra):
    return dict(id='worker', engine=engine, database='real_db', schema='tenant_schema', table='worker',
                columns=['id', 'owner_id'], uniqueConstraints=[['id']], **extra)


class ReadinessTest(unittest.TestCase):
    def check(self, items, connector, errors=()):
        return readiness.check_readiness(dict(fixtureSchema=items, configurationFingerprint='config',
                                             executionContractHash='contract'), connector, 'run', ['selected'], errors)

    def test_all_missing_metadata_collected_without_write(self):
        clients = []
        def connect(contract):
            client = Client(); clients.append(client); return client, 'real_db'
        second = item('postgresql'); second['id'] = 'assignment'
        report = self.check([item(), second], connect)
        self.assertEqual([c['category'] for c in report['checks']], ['DATA_SCHEMA_CONTRACT'] * 2)
        for check in report['checks']:
            self.assertIn('missing column: id', check['detail'])
            self.assertIn('missing column: owner_id', check['detail'])
            self.assertIn('missing unique key: id', check['detail'])
        self.assertTrue(all(c.closed for c in clients))
        self.assertEqual(clients[1].queries[0][1], ('real_db', 'tenant_schema', 'worker'))

    def test_actual_database_binding_and_connection_error(self):
        report = self.check([item()], lambda _: (Client(), 'wrong_database'))
        self.assertEqual(report['checks'][0]['category'], 'CONFIG_INFRA')
        def unavailable(_): raise OSError('password=do-not-persist')
        report = self.check([item()], unavailable)
        self.assertNotIn('do-not-persist', str(report))
        self.assertEqual(report['checks'][0]['category'], 'CONFIG_INFRA')

    def test_complete_relational_metadata(self):
        client = Client([('id',), ('owner_id',)], [('PRIMARY', 'id', 1)])
        report = self.check([item()], lambda _: (client, 'real_db'))
        self.assertEqual(report['result'], 'PASS')
        self.assertEqual(report['runId'], 'run')

    def test_mongo_create_on_write_is_explicit(self):
        class Mongo:
            def list_collection_names(self): return []
        contract = item('mongodb', collectionPolicy='create-on-write'); contract['uniqueConstraints'] = []
        self.assertEqual(readiness.inspect_mongodb(Mongo(), contract), [])
        contract['uniqueConstraints'] = [['owner_id']]
        self.assertTrue(readiness.inspect_mongodb(Mongo(), contract))
        contract['uniqueConstraints'] = []; contract['collectionPolicy'] = 'existing'
        self.assertTrue(readiness.inspect_mongodb(Mongo(), contract))

    def test_mongo_does_not_require_document_fields(self):
        class Mongo:
            def list_collection_names(self): return ['worker']
            def __getitem__(self, _): return self
            def index_information(self): return {'owner': {'key': [('owner_id', 1)], 'unique': True}}
        contract = item('mongodb', collectionPolicy='existing'); contract['uniqueConstraints'] = [['owner_id']]
        self.assertEqual(readiness.inspect_mongodb(Mongo(), contract), [])


if __name__ == '__main__': unittest.main()
