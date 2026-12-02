"""consultar.py casas: lectura del contexto por casa (facción / neutral) que escribe Mercado.

El fixture tests/fixtures/casas-agente.json es sintético, generado con
desktop/src/casas.js (fusionarCasas + contextoAgenteCasas, día 2525): grupo PvP,
personaje de la Horda, comisión supuesta 5 % / 15 %. Seda (4306): Horda 100, neutral
140 → neutral. Lino (2589): Horda 50, neutral 52 → facción. Loto púrpura (8831) solo en
la neutral.
"""
import os
import sys
import unittest

ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), os.pardir))
SCRIPT = os.path.join(ROOT, 'skills', 'wow-forever', 'scripts', 'consultar.py')
FIX = os.path.join(ROOT, 'tests', 'fixtures', 'casas-agente.json')
sys.path.insert(0, os.path.dirname(SCRIPT))
import consultar  # noqa: E402


def correr(*args):
    lineas = []
    code = consultar.main(list(args), out=lineas.append)
    return code, '\n'.join(lineas)


class TestCasasCli(unittest.TestCase):
    def test_lista_con_comision_supuesta(self):
        code, txt = correr('casas', '--archivo', FIX)
        self.assertEqual(code, 0)
        self.assertIn('grupo PvP · tu facción: Horda', txt)
        self.assertIn('SUPUESTO de Classic', txt)
        self.assertIn('subastador 8661', txt)
        self.assertIn('conviene la neutral en 1, tu facción en 1', txt)
        self.assertIn('vende en la neutral (+25%)', txt)
        self.assertIn('vende en tu facción (-6%)', txt)
        self.assertNotIn('Loto', txt.split('Conviene', 1)[1].split('Mínimo típico')[0])

    def test_todos_incluye_una_sola_casa(self):
        code, txt = correr('casas', '--todos', '--archivo', FIX)
        self.assertEqual(code, 0)
        self.assertIn('falta mirarlo en tu facción', txt)

    def test_item_por_id_explica_empate(self):
        code, txt = correr('casas', '4306', '--archivo', FIX)
        self.assertEqual(code, 0)
        self.assertIn('[4306]', txt)
        self.assertIn('neto 95c', txt)
        self.assertIn('neto 1p 19c', txt)
        self.assertIn('empata con tu facción a partir de 1p 12c', txt)

    def test_item_no_visto_y_grupo_inexistente(self):
        code, txt = correr('casas', '999999', '--archivo', FIX)
        self.assertEqual(code, 0)
        self.assertIn('no se vio en ninguna casa', txt)
        code, txt = correr('casas', '--grupo', 'PvE', '--archivo', FIX)
        self.assertEqual(code, 2)
        self.assertIn('no hay datos del grupo PvE', txt)

    def test_sin_archivo_explica_como_conseguirlo(self):
        code, txt = correr('casas', '--archivo', os.path.join(ROOT, 'tests', 'fixtures', 'no-existe.json'))
        self.assertEqual(code, 2)
        self.assertIn('WoWForeverBridge 1.4.0', txt)


if __name__ == '__main__':
    unittest.main()
