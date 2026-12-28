// Dois "celulares" (contextos isolados do Chromium) usando a camada de dados
// real contra os emuladores. Rode com tools/e2e/run.sh.
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import path from 'node:path';
import { chromium } from 'playwright';

const APP = process.env.APP_DIR;
const ORIGIN = 'http://localhost:5055';
const PROJECT = 'demo-vamos-as-compras';
const DB = `http://127.0.0.1:8080/v1/projects/${PROJECT}/databases/(default)/documents`;
const sdkDir = path.dirname(createRequire(import.meta.url).resolve('firebase/package.json'));
const types = { '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript',
  '.json': 'application/json', '.wasm': 'application/wasm', '.png': 'image/png' };
const verbose = !!process.env.VERBOSE;

async function serve(route, file) {
  try {
    await route.fulfill({
      body: await readFile(file),
      contentType: types[path.extname(file)] ?? 'application/octet-stream',
      headers: { 'access-control-allow-origin': '*' },
    });
  } catch {
    await route.fulfill({ status: 404, body: '' });
  }
}

class Phone {
  constructor(label, context) { this.label = label; this.context = context; }

  static async open(browser, label) {
    // The permission lets a page not served by a real local server reach the
    // emulators on the loopback address.
    const context = await browser.newContext({
      serviceWorkers: 'block', permissions: ['local-network-access'],
    });
    // App and SDK come from disk, so the page can be reopened while offline,
    // as an installed app would. Only the emulators are on the "network".
    await context.route((u) => !['127.0.0.1:8080', '127.0.0.1:9099'].includes(u.host), (route) => {
      const url = new URL(route.request().url());
      if (url.origin === ORIGIN) {
        return serve(route, path.join(APP, url.pathname === '/' ? 'index.html' : url.pathname));
      }
      const sdk = url.href.match(/^https:\/\/www\.gstatic\.com\/firebasejs\/[^/]+\/([\w-]+\.js)$/);
      if (!sdk && verbose) console.log(`   bloqueado (fora dos emuladores): ${url.host}${url.pathname}`);
      return sdk ? serve(route, path.join(sdkDir, sdk[1])) : route.abort();
    });
    const phone = new Phone(label, context);
    await phone.start();
    return phone;
  }

  async start() {
    this.page = await this.context.newPage();
    this.page.on('console', (m) => verbose && console.log(`   [${this.label}] ${m.text()}`));
    this.page.on('pageerror', (e) => console.log(`   [${this.label}] ERRO ${e}`));
    await this.page.goto(ORIGIN);
    await this.page.waitForFunction(() => typeof window.e2e === 'function', null, { timeout: 60000 });
  }

  async reopen() { await this.page.close(); await this.start(); }
  offline(on) { return this.context.setOffline(on); }

  async call(command, args = {}) {
    const raw = await this.page.evaluate(([c, a]) => window.e2e(c, a), [command, JSON.stringify(args)]);
    const { ok, error } = JSON.parse(raw);
    if (error) throw new Error(error);
    return ok;
  }

  async until(what, check, timeout = 30000) {
    const limit = Date.now() + timeout;
    let state;
    for (;;) {
      state = await this.call('state');
      if (check(state)) return state;
      if (Date.now() > limit) {
        throw new Error(`${this.label}: esperando "${what}": ${JSON.stringify({ ...state,
          pantry: state.pantry?.filter((i) => !/^i\d+$/.test(i.id)).map((i) => [i.id, i.qty]),
          list: state.list?.map((i) => [i.id, i.qty, i.checked]),
          movements: state.movements?.length })}`);
      }
      await new Promise((r) => setTimeout(r, 100));
    }
  }

  /// On the web, leaving erases this browser's copy and reloads the page.
  async signOut() {
    const reloaded = this.page.waitForEvent('load', { timeout: 30000 });
    await this.call('signOut').catch((e) => {
      if (!/context was destroyed|navigation/i.test(String(e))) throw e;
    });
    await reloaded;
    await this.page.waitForFunction(() => typeof window.e2e === 'function', null, { timeout: 60000 });
  }

  /// Documents that Firestore keeps in this browser.
  cachedDocuments() {
    return this.page.evaluate(async () => {
      let count = 0;
      for (const { name } of await indexedDB.databases()) {
        if (!name.startsWith('firestore')) continue;
        const db = await new Promise((ok, no) => {
          const r = indexedDB.open(name); r.onsuccess = () => ok(r.result); r.onerror = no;
        });
        for (const store of [...db.objectStoreNames].filter((s) => /^remoteDocuments/.test(s))) {
          count += await new Promise((ok, no) => {
            const r = db.transaction(store).objectStore(store).count();
            r.onsuccess = () => ok(r.result); r.onerror = no;
          });
        }
        db.close();
      }
      return count;
    });
  }

  synced() { return this.until('tudo sincronizado', (s) => s.pending === false, 60000); }
}

// Reads the server directly, bypassing rules and both phones' caches.
const value = (v) => 'mapValue' in v ? fields(v.mapValue.fields) : 'integerValue' in v
  ? Number(v.integerValue) : 'nullValue' in v ? null : Object.values(v)[0];
const fields = (f = {}) => Object.fromEntries(Object.entries(f).map(([k, v]) => [k, value(v)]));
async function server(houseId, collection) {
  const docs = new Map();
  let token = '';
  do {
    const res = await fetch(`${DB}/houses/${houseId}/${collection}?pageSize=100&pageToken=${encodeURIComponent(token)}`,
      { headers: { authorization: 'Bearer owner' } });
    assert.equal(res.status, 200);
    const page = await res.json();
    for (const d of page.documents ?? []) docs.set(d.name.split('/').pop(), fields(d.fields));
    token = page.nextPageToken ?? '';
  } while (token);
  return docs;
}

const item = (s, id) => s.pantry?.find((i) => i.id === id);
const line = (s, id) => s.list?.find((i) => i.id === id);
const buy = (pantryItemId, qty, name = 'NOME DO CUPOM') => ({ name, qty, unit: 'un', totalCents: 500, pantryItemId });
const rice = { id: 'arroz', name: 'Arroz', unit: 'kg', qty: 10, minQty: 1, targetQty: 5 };

let failed = 0;
async function scenario(name, body) {
  const start = Date.now();
  try {
    await body();
    console.log(`PASSOU  ${name} (${Date.now() - start} ms)`);
  } catch (e) {
    failed++;
    console.log(`FALHOU  ${name}\n${e.stack}`);
    if (name.startsWith('1.')) process.exit(1); // Sem casa, nada mais faz sentido.
  }
}

const browser = await chromium.launch();
const a = await Phone.open(browser, 'A');
const b = await Phone.open(browser, 'B');
const phones = [a, b];
let house;

/// Both phones online and with nothing left to send.
async function settle() {
  for (const p of phones) await p.offline(false);
  for (const p of phones) await p.synced();
}

await scenario('1. A cria conta, casa e convite; B entra', async () => {
  await a.until('deslogado', (s) => s.user === null);
  await a.call('signUp', { name: 'Ana', email: 'ana@exemplo.com', password: 'segredo1' });
  await a.until('conta', (s) => s.user?.name === 'Ana' && s.user.houseId === null);
  await assert.rejects(b.call('signIn', { email: 'ana@exemplo.com', password: 'errada1' }), /incorretos/);
  await a.call('createHouse', { name: 'Lar' });
  house = (await a.until('casa', (s) => s.members)).user.houseId;
  const code = await a.call('createInvite');
  await b.call('signUp', { name: 'Bia', email: 'bia@exemplo.com', password: 'segredo2' });
  await assert.rejects(b.call('joinHouse', { code: 'ZZZZZZZZ' }), /inválido/);
  await b.call('joinHouse', { code });
  for (const p of phones) {
    const s = await p.until('2 membros', (x) => Object.keys(x.members ?? {}).length === 2
      && x.pantry && x.list && x.purchases && x.movements);
    assert.deepEqual(Object.values(s.members).sort(), ['Ana', 'Bia']);
    assert.deepEqual(s.errors, []);
  }
});

await scenario('2. Retiradas simultâneas nos dois celulares se somam', async () => {
  await a.call('savePantry', rice);
  for (const p of phones) await p.until('arroz', (s) => item(s, 'arroz')?.qty === 10);
  await Promise.all(phones.map((p, i) => p.call('withdraw', { id: 'arroz', qty: i ? 0.5 : 1, times: 5 })));
  for (const p of phones) await p.until('2,5', (s) => item(s, 'arroz')?.qty === 2.5 && s.movements.length === 10);
  await settle();
  assert.equal((await server(house, 'pantry')).get('arroz').qty, 2.5);
  const by = [...(await server(house, 'movements')).values()].map((m) => m.byName);
  assert.equal(by.filter((n) => n === 'Ana').length, 5);
  assert.equal(by.filter((n) => n === 'Bia').length, 5);
});

await scenario('3. A offline marca, retira, adiciona e apaga; fecha e reabre o app offline; volta e B recebe', async () => {
  await a.call('addList', { items: [{ id: 'leite', name: 'Leite' }, { id: 'pao', name: 'Pão' }] });
  await a.call('savePantry', { ...rice, id: 'velho', name: 'Velho' });
  for (const p of phones) await p.until('lista', (s) => s.list.length === 2 && item(s, 'velho'));
  await settle();
  await a.offline(true);
  await a.call('check', { id: 'leite', paidCents: 599 });
  await a.call('withdraw', { id: 'arroz', qty: 1 });
  await a.call('addList', { items: [{ id: 'cafe', name: 'Café' }] });
  await a.call('deletePantry', { id: 'velho' });
  await b.call('withdraw', { id: 'arroz', qty: 0.5 });
  const mine = (s) => line(s, 'leite')?.paidCents === 599 && line(s, 'cafe') && item(s, 'arroz')?.qty === 1.5
    && !item(s, 'velho');
  await a.until('mudanças locais imediatas', (s) => mine(s) && s.pending === true, 3000);
  await b.until('B segue sem ver', (s) => item(s, 'arroz')?.qty === 2 && !line(s, 'cafe'));

  await a.reopen();
  const s = await a.until('reaberto offline com tudo', (x) => mine(x) && x.pending === true);
  assert.equal(s.user.name, 'Ana');
  assert.ok(!(await server(house, 'list')).has('cafe'), 'nada deveria ter chegado ao servidor');

  await a.offline(false);
  const got = await b.until('B recebe tudo', (x) => line(x, 'leite')?.checked && line(x, 'cafe')
    && item(x, 'arroz')?.qty === 1 && !item(x, 'velho'));
  assert.equal(line(got, 'leite').paidCents, 599);
  assert.equal(line(got, 'leite').checkedByName, 'Ana');
  await settle();
  assert.equal((await server(house, 'pantry')).get('arroz').qty, 1);
  assert.equal((await server(house, 'movements')).size, 12);
});

await scenario('4a. Mesma compra fechada ao mesmo tempo nos dois celulares não duplica', async () => {
  const purchase = { id: 'compra-a', items: [buy('arroz', 3)], listItemIds: ['leite'] };
  await Promise.all(phones.map((p) => p.call('closePurchase', purchase)));
  for (const p of phones) await p.until('compra', (s) => s.purchases.includes('compra-a') && item(s, 'arroz')?.qty === 4 && !line(s, 'leite'));
  await settle();
  const pantry = await server(house, 'pantry');
  assert.equal(pantry.get('arroz').qty, 4);
  assert.equal(pantry.get('arroz').name, 'Arroz');
  assert.equal((await server(house, 'movements')).size, 13);
});

await scenario('4b. Mesma compra fechada offline nos dois, um deles reaberto: não duplica', async () => {
  for (const p of phones) await p.offline(true);
  const purchase = { id: 'compra-b', items: [buy('arroz', 2), buy('novo', 6)], listItemIds: ['pao'],
    newItems: [{ id: 'novo', name: 'Ovos', qty: 0 }] };
  for (const p of phones) {
    await p.call('closePurchase', purchase);
    await p.until('local', (s) => item(s, 'arroz')?.qty === 6 && s.purchases.includes('compra-b'));
  }
  await b.reopen();
  await b.until('local após reabrir', (s) => item(s, 'arroz')?.qty === 6);
  await b.call('closePurchase', purchase); // Toque repetido depois de reabrir.
  await settle();
  for (const p of phones) await p.until('sem duplicar', (s) => item(s, 'arroz')?.qty === 6 && item(s, 'novo')?.qty === 6);
  const pantry = await server(house, 'pantry');
  assert.equal(pantry.get('arroz').qty, 6);
  assert.equal(pantry.get('novo').qty, 6);
  assert.equal((await server(house, 'movements')).size, 15);
  assert.equal((await server(house, 'purchases')).size, 2);
});

await scenario('5. Compra de 150 itens, todos novos, passa inteira pelas regras', async () => {
  const ids = Array.from({ length: 150 }, (_, i) => `i${i}`);
  await a.call('addList', { items: ids.map((id) => ({ id, name: `Item ${id}` })) });
  await b.until('150 na lista', (s) => s.list.length >= 150);
  await a.call('closePurchase', { id: 'mensal', items: ids.map((id) => buy(id, 2)), listItemIds: ids,
    newItems: ids.map((id) => ({ id, name: `Item ${id}`, qty: 0 })) });
  await b.until('B recebe', (s) => s.purchases.includes('mensal') && ids.every((id) => item(s, id)?.qty === 2)
    && !ids.some((id) => line(s, id)), 60000);
  await settle();
  const pantry = await server(house, 'pantry');
  assert.ok(ids.every((id) => pantry.get(id)?.qty === 2));
  assert.equal((await server(house, 'movements')).size, 165);
  assert.equal((await server(house, 'list')).get('i149').closedBy, 'mensal');
  assert.deepEqual((await a.call('state')).errors, []);
});

await scenario('6. B apaga o item enquanto A, offline, fecha a compra', async () => {
  await a.offline(true);
  await a.call('closePurchase', { id: 'compra-c', items: [buy('arroz', 4)] });
  await b.call('deletePantry', { id: 'arroz' });
  await b.until('apagado', (s) => !item(s, 'arroz') && s.pending === false);
  await a.offline(false);
  for (const p of phones) {
    const s = await p.until('item volta', (x) => item(x, 'arroz')?.qty === 4 && x.purchases.includes('compra-c'));
    const r = item(s, 'arroz');
    assert.deepEqual([r.name, r.unit, r.targetQty], ['Arroz', 'kg', 5]);
  }
  await settle();
  assert.equal((await server(house, 'pantry')).get('arroz').qty, 4);
});

await scenario('7. A, offline, retira e edita itens que B apagou ou comprou: histórico fica, item não volta, aviso claro', async () => {
  await a.call('addList', { items: [{ id: 'sal', name: 'Sal' }] });
  await b.until('sal', (s) => line(s, 'sal'));
  await a.offline(true);
  await a.call('withdraw', { id: 'novo', qty: 1 });
  await a.call('check', { id: 'sal', paidCents: 100 });
  await b.call('deletePantry', { id: 'novo' });
  // Um lote só com exclusões, também em B.
  await b.call('closePurchase', { id: 'compra-d', items: [buy(null, 1)], listItemIds: ['sal'] });
  await b.until('apagados', (s) => !item(s, 'novo') && !line(s, 'sal') && s.pending === false);
  const before = (await server(house, 'movements')).size;
  await a.offline(false);
  const s = await a.until('aviso', (x) => x.errors.length > 0 && x.pending === false);
  assert.match(s.errors.join(), /compra fechada no outro celular/);
  await settle();
  for (const p of phones) await p.until('não voltou', (x) => !item(x, 'novo') && !line(x, 'sal'));
  assert.equal((await server(house, 'movements')).size, before + 1);
});

await scenario('8. Mesmo cupom substitui a compra nos dois celulares, offline: só a diferença, uma vez', async () => {
  const replacement = (id) => ({ id, replacesId: 'compra-c', items: [buy('arroz', 1), buy('i0', 1)] });
  for (const p of phones) await p.offline(true);
  await a.call('closePurchase', replacement('cupom-a'));
  await b.call('closePurchase', replacement('cupom-b')); // Chave não lida: id diferente.
  for (const p of phones) await p.until('local', (s) => item(s, 'arroz')?.qty === 1 && !s.purchases.includes('compra-c'));
  await a.offline(false);
  await a.synced();
  await b.offline(false);
  const s = await b.until('aviso', (x) => x.errors.some((e) => /já foi conferida/.test(e)) && x.pending === false);
  assert.equal(item(s, 'arroz').qty, 1);
  for (const p of phones) await p.until('só o primeiro', (x) => x.purchases.includes('cupom-a')
    && !x.purchases.includes('cupom-b') && !x.purchases.includes('compra-c') && item(x, 'i0').qty === 3);
  const movements = [...(await server(house, 'movements')).entries()].filter(([id]) => id.startsWith('cupom'));
  assert.deepEqual(movements.map(([id, m]) => [id, m.delta, m.type]).sort(),
    [['cupom-a_arroz', -3, 'adjustment'], ['cupom-a_i0', 1, 'purchase']]);
  assert.equal((await server(house, 'pantry')).get('arroz').qty, 1);
});

await scenario('9. A fecha {suco, cha} e B, sem sinal, fecha {suco, bolo}: suco conta uma vez e bolo continua marcado', async () => {
  const add = ['suco', 'cha', 'bolo', 'gelo'].map((id) => ({ id, name: id, checked: true, paidCents: 300 }));
  await a.call('addList', { items: add });
  for (const p of phones) await p.until('lista', (s) => add.every((i) => line(s, i.id)));
  await settle();
  const close = (p, id, ids) => p.call('closePurchase', { id, listItemIds: ids,
    items: ids.map((i) => buy(`p-${i}`, 1, i)) });
  await b.offline(true);
  await b.call('removeList', { ids: ['gelo'] }); // B remove; A compra mesmo assim.
  await close(b, 'fecha-b', ['suco', 'bolo']);
  await b.until('local', (s) => !line(s, 'suco') && !line(s, 'bolo') && !line(s, 'gelo'));
  await b.reopen(); // O lote recusado tem de se desfazer mesmo após reabrir.
  await close(a, 'fecha-a', ['suco', 'cha', 'gelo']);
  await a.synced();
  await b.offline(false);
  for (const p of phones) {
    const s = await p.until('só bolo sobra', (x) => !line(x, 'suco') && !line(x, 'cha') && !line(x, 'gelo')
      && line(x, 'bolo')?.checked && item(x, 'p-suco')?.qty === 1 && !x.purchases.includes('fecha-b'));
    assert.equal(line(s, 'bolo').paidCents, 300);
    assert.ok(!item(s, 'p-bolo'));
  }
  await close(b, 'fecha-b2', ['bolo']);
  await a.until('bolo comprado', (s) => !line(s, 'bolo') && item(s, 'p-bolo')?.qty === 1);
  await settle();
  const pantry = await server(house, 'pantry');
  assert.deepEqual(['suco', 'cha', 'bolo', 'gelo'].map((i) => pantry.get(`p-${i}`).qty), [1, 1, 1, 1]);
});

await scenario('10. Recusa com o app aberto avisa; quantidades mudadas nos dois se somam', async () => {
  await a.call('addList', { items: [{ id: 'uva', name: 'Uva', qty: 1 }, { id: 'mel', name: 'Mel', qty: 1, checked: true }] });
  for (const p of phones) await p.until('lista', (s) => line(s, 'uva') && line(s, 'mel'));
  await b.offline(true);
  await b.call('setQty', { id: 'uva', qty: 2 });
  await b.call('closePurchase', { id: 'mel-b', items: [buy('p-mel', 1)], listItemIds: ['mel'] });
  await a.call('setQty', { id: 'uva', qty: 3 });
  await a.call('closePurchase', { id: 'mel-a', items: [buy('p-mel', 1)], listItemIds: ['mel'] });
  await a.synced();
  await b.offline(false);
  await b.until('aviso', (s) => s.errors.some((e) => /já tinha sido fechada/.test(e)) && s.pending === false);
  for (const p of phones) await p.until('4 uvas, 1 mel', (s) => line(s, 'uva')?.qty === 4 && item(s, 'p-mel')?.qty === 1);
});

await scenario('11. Anular a mesma compra nos dois celulares, um offline, devolve o estoque uma vez', async () => {
  await b.offline(true);
  for (const p of phones) await p.call('voidPurchase', { id: 'mel-a' });
  for (const p of phones) await p.until('local', (s) => item(s, 'p-mel')?.qty === 0 && !s.purchases.includes('mel-a'));
  await a.synced();
  const before = (await b.call('state')).errors.length;
  await settle();
  for (const p of phones) await p.until('uma vez', (s) => item(s, 'p-mel')?.qty === 0 && !s.purchases.includes('mel-a'));
  assert.equal((await b.call('state')).errors.length, before);
  assert.equal((await server(house, 'pantry')).get('p-mel').qty, 0);
  const [m, ...rest] = [...(await server(house, 'movements')).values()].filter((x) => x.pantryItemId === 'p-mel' && x.delta < 0);
  assert.deepEqual([m.delta, m.type, rest.length], [-1, 'adjustment', 0]);
  await b.call('closePurchase', { id: 'mel-a', items: [buy('p-mel', 2)] }); // Mesmo cupom, salvo de novo.
  await a.until('salvo de novo', (s) => item(s, 'p-mel')?.qty === 2 && s.purchases.includes('mel-a+'));
});

await scenario('12. Sair da conta e entrar de novo recupera a casa', async () => {
  await a.signOut();
  await a.until('saiu', (s) => s.user === null);
  await a.call('signIn', { email: 'ana@exemplo.com', password: 'segredo1' });
  await a.until('voltou', (s) => s.user?.houseId === house && item(s, 'arroz')?.qty === 1);
});

await scenario('13. Sair no navegador apaga a cópia local da casa', async () => {
  await b.synced();
  assert.ok(await b.cachedDocuments() > 0);
  await b.signOut();
  await b.until('saiu', (s) => s.user === null);
  assert.equal(await b.cachedDocuments(), 0);
  await b.call('signIn', { email: 'bia@exemplo.com', password: 'segredo2' });
  await b.until('voltou', (s) => s.user?.houseId === house && item(s, 'arroz')?.qty === 1);
});

await scenario('14. Pessoa removida perde o acesso na hora e volta só com convite novo', async () => {
  const old = await a.call('createInvite');
  const bia = (await b.call('state')).user.uid;
  await assert.rejects(b.call('removeMember', { uid: (await a.call('state')).user.uid }), /criou a casa/);
  await a.call('removeMember', { uid: bia });
  await a.until('1 membro', (s) => Object.keys(s.members).length === 1);
  await b.until('sem casa', (s) => s.user?.houseId === null);
  await assert.rejects(b.call('joinHouse', { code: old }), /inválido/);
  const cancelled = await a.call('createInvite');
  await a.call('cancelInvite');
  await assert.rejects(b.call('joinHouse', { code: cancelled }), /inválido/);
  await b.call('joinHouse', { code: await a.call('createInvite') });
  await b.until('voltou', (s) => s.user?.houseId === house && item(s, 'arroz')?.qty === 1);
});

await scenario('15. Quem criou a casa sai, e a outra pessoa continua', async () => {
  await a.call('leaveHouse');
  await a.until('sem casa', (s) => s.user?.houseId === null);
  await b.until('sozinha', (s) => Object.keys(s.members).length === 1);
  await assert.rejects(b.call('leaveHouse'), /Só você/);
  await a.call('createHouse', { name: 'Casa nova' });
  await assert.rejects(a.call('createHouse', { name: 'Outra' }), /já faz parte/);
  await a.until('casa nova', (s) => s.user?.houseId && s.user.houseId !== house && s.pantry?.length === 0);
});

await browser.close();
console.log(failed ? `\n${failed} cenário(s) falharam` : '\nTodos os cenários passaram');
process.exit(failed ? 1 : 0);
