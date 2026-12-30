// Testa firestore.rules no emulador oficial. Rode com: npm install && npm test
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, test } from 'node:test';
import assert from 'node:assert/strict';
import {
  assertFails, assertSucceeds, initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  Timestamp, arrayRemove, arrayUnion, collection, collectionGroup, deleteDoc, deleteField, doc, getDoc, getDocs,
  increment, runTransaction, serverTimestamp, setDoc, setLogLevel, updateDoc, writeBatch,
} from 'firebase/firestore';

const HOUSE = 'casa1';
const CODE = 'ABCDEFG2';
const HOUR = 3600 * 1000;
let env, ana, bia, eve, anon;

before(async () => {
  setLogLevel('silent');
  env = await initializeTestEnvironment({
    projectId: 'demo-vamos-as-compras',
    firestore: { rules: readFileSync(new URL('../../firestore.rules', import.meta.url), 'utf8') },
  });
});
after(() => env.cleanup());

const inHours = (h) => Timestamp.fromMillis(Date.now() + h * HOUR);
const h = (db, ...path) => doc(db, 'houses', HOUSE, ...path);
const pantry = (over = {}) => ({
  name: 'Arroz', category: 'outros', unit: 'un', qty: 2, minQty: 1, targetQty: 4,
  emoji: null, imageUrl: null, imageCredit: null, ...over,
});
const listItem = (over = {}) => ({
  name: 'Leite', category: 'outros', unit: 'un', qty: 1, emoji: null, imageUrl: null,
  pantryItemId: null, addedByName: 'Ana', checked: false, checkedByName: null,
  paidCents: null, createdAt: Date.now(), ...over,
});
const movement = (uid, over = {}) => ({
  pantryItemId: 'arroz', itemName: 'Arroz', delta: -1, type: 'withdrawal',
  byUid: uid, byName: 'Ana', at: Date.now(), ...over,
});
const purchase = (over = {}) => ({
  market: 'Mercado', byName: 'Ana', at: Date.now(), items: [], totalCents: 1000,
  source: 'list', receiptKey: null, ...over,
});
const join = (db, uid, over = {}) => updateDoc(h(db), {
  memberIds: arrayUnion(uid), [`members.${uid}`]: 'Eva', joinCode: CODE,
  inviteCode: null, inviteUntil: null, ...over,
});
const remove = (db, uid, over = {}) => updateDoc(h(db), {
  memberIds: arrayRemove(uid), [`members.${uid}`]: deleteField(),
  inviteCode: null, inviteUntil: null, ...over,
});

beforeEach(async () => {
  await env.clearFirestore();
  ana = env.authenticatedContext('ana').firestore();
  bia = env.authenticatedContext('bia').firestore();
  eve = env.authenticatedContext('eve').firestore();
  anon = env.unauthenticatedContext().firestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(h(db), {
      name: 'Nossa casa', city: 'Curitiba', memberIds: ['ana', 'bia'],
      members: { ana: 'Ana', bia: 'Bia' },
      inviteCode: CODE, inviteUntil: inHours(48),
    });
    await setDoc(doc(db, 'houses', 'casa2'), {
      name: 'Outra', city: 'Curitiba', memberIds: ['zoe'], members: { zoe: 'Zoe' },
    });
    await setDoc(doc(db, 'invites', CODE), { houseId: HOUSE, createdBy: 'ana', expiresAt: inHours(48) });
    await setDoc(h(db, 'pantry', 'arroz'), pantry());
    await setDoc(h(db, 'list', 'leite'), listItem());
    await setDoc(h(db, 'purchases', 'p0'), purchase());
    await setDoc(h(db, 'movements', 'm0'), movement('ana'));
  });
});

test('perfil: só o dono lê e grava', async () => {
  await assertSucceeds(setDoc(doc(ana, 'users/ana'), { name: 'Ana', houseId: HOUSE }));
  await assertSucceeds(getDoc(doc(ana, 'users/ana')));
  await assertFails(getDoc(doc(bia, 'users/ana')));
  await assertFails(setDoc(doc(bia, 'users/ana'), { name: 'X' }));
  await assertFails(getDoc(doc(anon, 'users/ana')));
  await assertFails(setDoc(doc(ana, 'users/ana'), { name: 'Ana', admin: true }));
});

test('casa: membro lê; estranho e anônimo não leem nada', async () => {
  await assertSucceeds(getDoc(h(ana)));
  for (const db of [eve, anon]) {
    await assertFails(getDoc(h(db)));
    for (const c of ['pantry', 'list', 'purchases', 'movements']) {
      await assertFails(getDocs(collection(db, 'houses', HOUSE, c)));
    }
    await assertFails(setDoc(h(db, 'pantry', 'x'), pantry()));
    await assertFails(setDoc(h(db, 'list', 'x'), listItem()));
    await assertFails(setDoc(h(db, 'purchases', 'x'), purchase()));
    await assertFails(setDoc(h(db, 'movements', 'x'), movement('eve')));
    await assertFails(deleteDoc(h(db, 'pantry', 'arroz')));
  }
});

test('ninguém lista casas, convites nem subcoleções de todas as casas', async () => {
  for (const db of [ana, eve, anon]) {
    await assertFails(getDocs(collection(db, 'houses')));
    await assertFails(getDocs(collection(db, 'invites')));
    await assertFails(getDocs(collection(db, 'users')));
    await assertFails(getDocs(collectionGroup(db, 'pantry')));
  }
});

test('criar casa: só com você dentro', async () => {
  const house = { name: 'Casa', city: 'Curitiba', memberIds: ['eve'], members: { eve: 'Eva' } };
  const create = (id, over) => {
    const b = writeBatch(eve);
    b.set(doc(eve, 'houses', id), { ...house, ...over });
    b.set(doc(eve, 'users/eve'), { name: 'Eva', houseId: id });
    return b.commit();
  };
  await assertSucceeds(create('nova', {}));
  await assertFails(create('n2', { memberIds: ['eve', 'ana'], members: { eve: 'Eva', ana: 'Ana' } }));
  await assertFails(create('n3', { memberIds: ['ana'] }));
  await assertFails(create('n4', { memberIds: [] }));
  await assertFails(create('n5', { extra: 1 }));
  await assertFails(create('n6', { name: 7 }));
});

test('convite: membro cria com validade de até 48 h; estranho não', async () => {
  const invite = (db, uid, code, over = {}) => setDoc(doc(db, 'invites', code),
    { houseId: HOUSE, createdBy: uid, expiresAt: inHours(48), ...over });
  await assertSucceeds(invite(ana, 'ana', 'HJKMNPQ3'));
  await assertFails(invite(eve, 'eve', 'HJKMNPQ4'));
  await assertFails(invite(ana, 'bia', 'HJKMNPQ5'));
  await assertFails(invite(ana, 'ana', 'HJKMNPQ6', { expiresAt: inHours(72) }));
  await assertFails(invite(ana, 'ana', 'HJKMNPQ7', { houseId: 'casa2' }));
  await assertFails(invite(ana, 'ana', 'curto'));
  await assertFails(invite(ana, 'ana', CODE)); // já existe: não sobrescreve
  await assertFails(deleteDoc(doc(ana, 'invites', CODE)));
  await assertFails(getDoc(doc(anon, 'invites', CODE)));
  await assertSucceeds(getDoc(doc(eve, 'invites', CODE)));
});

test('entrar na casa: a transação do app funciona', async () => {
  await assertSucceeds(runTransaction(eve, async (tx) => {
    await tx.get(doc(eve, 'invites', CODE));
    await tx.get(doc(eve, 'users/eve'));
    tx.update(h(eve), { memberIds: arrayUnion('eve'), 'members.eve': 'Eva', joinCode: CODE, inviteCode: null, inviteUntil: null });
    tx.set(doc(eve, 'users/eve'), { name: 'Eva', houseId: HOUSE });
  }));
  const house = (await assertSucceeds(getDoc(h(eve)))).data();
  assert.deepEqual(house.memberIds, ['ana', 'bia', 'eve']);
  await assertFails(join(env.authenticatedContext('leo').firestore(), 'leo')); // já foi usado
  await assertSucceeds(getDocs(collection(eve, 'houses', HOUSE, 'pantry')));
});

test('entrar na casa: recusa convite vencido, de outra casa, inexistente ou ausente', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'invites', 'VENCDQ22'), { houseId: HOUSE, createdBy: 'ana', expiresAt: inHours(-1) });
    await setDoc(h(db), { inviteCode: 'VENCDQ22' }, { merge: true });
    await setDoc(doc(db, 'invites', 'QUTRACA2'), { houseId: 'casa2', createdBy: 'zoe', expiresAt: inHours(48) });
  });
  await assertFails(join(eve, 'eve', { joinCode: 'VENCDQ22' }));
  await assertFails(join(eve, 'eve', { joinCode: 'QUTRACA2' }));
  await assertFails(join(eve, 'eve', { joinCode: 'NAQEXST2' }));
  await assertFails(updateDoc(h(eve), { memberIds: arrayUnion('eve'), 'members.eve': 'Eva' }));
  await assertFails(join(anon, 'eve'));
});

test('entrar na casa: só acrescenta a si mesmo e nada mais', async () => {
  await assertFails(join(eve, 'mallory'));
  await assertFails(join(eve, 'eve', { memberIds: arrayUnion('eve', 'mallory') }));
  await assertFails(join(eve, 'eve', { memberIds: ['eve'] }));
  await assertFails(join(eve, 'eve', { 'members.ana': 'Hackeada' }));
  await assertFails(join(eve, 'eve', { name: 'Minha' }));
});

test('convite: um por vez, e cancelar vale na hora', async () => {
  const issue = (db, uid, code, houseCode = code) => {
    const b = writeBatch(db);
    b.set(doc(db, 'invites', code), { houseId: HOUSE, createdBy: uid, expiresAt: inHours(48) });
    b.update(h(db), { inviteCode: houseCode, inviteUntil: inHours(48) });
    return b.commit();
  };
  await assertFails(updateDoc(h(eve), { inviteCode: null, inviteUntil: null }));
  await assertFails(issue(bia, 'bia', 'HJKMNPQ8', 'HJKMNPQ9')); // código sem convite
  await assertSucceeds(issue(bia, 'bia', 'HJKMNPQ3'));
  await assertFails(join(eve, 'eve')); // o anterior caiu
  await assertSucceeds(updateDoc(h(ana), { inviteCode: null, inviteUntil: null }));
  await assertFails(join(eve, 'eve', { joinCode: 'HJKMNPQ3' }));
  await assertSucceeds(issue(ana, 'ana', 'HJKMNPQ4'));
  await assertFails(join(eve, 'eve', { joinCode: 'HJKMNPQ4', inviteCode: 'HJKMNPQ4' })); // tem de gastar
  await assertSucceeds(join(eve, 'eve', { joinCode: 'HJKMNPQ4' }));
});

test('quem criou a casa remove; os outros só saem', async () => {
  await assertFails(remove(bia, 'ana'));
  await assertFails(remove(eve, 'bia'));
  await assertFails(remove(ana, 'bia', { inviteCode: CODE, inviteUntil: inHours(48) }));
  await assertFails(remove(ana, 'bia', { 'members.ana': 'Outra' }));
  await assertFails(updateDoc(h(ana), { memberIds: arrayRemove('bia'), inviteCode: null, inviteUntil: null }));
  await assertFails(updateDoc(h(ana), { memberIds: ['bia'], members: { ana: 'Ana' }, inviteCode: null, inviteUntil: null }));
  await assertFails(updateDoc(h(ana), { memberIds: [], members: {}, inviteCode: null, inviteUntil: null }));
  await assertSucceeds(remove(ana, 'bia'));
  await assertFails(getDoc(h(bia)));
  await assertFails(getDocs(collection(bia, 'houses', HOUSE, 'list')));
  await assertFails(join(bia, 'bia')); // o convite aberto caiu junto
  await assertFails(remove(ana, 'ana')); // a casa não fica sem ninguém
});

test('sair da casa: a transação do app; o próximo passa a cuidar dela', async () => {
  await assertSucceeds(runTransaction(ana, async (tx) => {
    await tx.get(h(ana));
    await tx.get(doc(ana, 'users/ana'));
    tx.update(h(ana), { memberIds: arrayRemove('ana'), 'members.ana': deleteField(), inviteCode: null, inviteUntil: null });
    tx.set(doc(ana, 'users/ana'), { name: 'Ana', houseId: null });
  }));
  await assertFails(getDoc(h(ana)));
  assert.deepEqual((await getDoc(h(bia))).data().memberIds, ['bia']);
});

test('dados que travariam os outros celulares são recusados', async () => {
  const far = Date.now() + 72 * HOUR;
  const put = (c, id, data) => setDoc(h(ana, c, id), data);
  for (const bad of [{ emoji: 5 }, { imageCredit: 1 }, { extra: 1 }, { category: 1 }, { qty: Infinity },
    { qty: NaN }, { minQty: 1e300 }, { backup: { name: 'x', unit: 1 } }, { backup: 'x' }, { emoji: 'x'.repeat(41) }]) {
    await assertFails(put('pantry', 'x', pantry(bad)));
  }
  await assertFails(put('pantry', 'x'.repeat(300), pantry()));
  for (const bad of [{ category: 5 }, { emoji: 5 }, { addedByName: 1 }, { checkedByName: 1 }, { extra: 1 },
    { qty: Infinity }, { createdAt: 9e15 }, { createdAt: far }, { createdAt: -1 }]) {
    await assertFails(put('list', 'x', listItem(bad)));
  }
  for (const bad of [{ delta: NaN }, { delta: 1e308 }, { at: 9e15 }, { at: far }, { extra: 1 }]) {
    await assertFails(put('movements', 'x', movement('ana', bad)));
  }
  for (const bad of [{ at: 9e15 }, { at: far }, { extra: 1 }, { items: Array(501).fill(1) },
    { byUid: 'bia' }, { totalCents: 1e12 }]) {
    await assertFails(put('purchases', 'x', purchase(bad)));
  }
  await assertFails(put('purchases', 'x'.repeat(300), purchase()));
  // Relógio adiantado em um dia e o formato do app continuam aceitos.
  await assertSucceeds(put('purchases', 'ok', purchase({ byUid: 'ana', at: Date.now() + 24 * HOUR, replacesId: null })));
  await assertSucceeds(put('movements', 'ok', movement('ana', { at: Date.now() + 24 * HOUR })));
});

test('marcas: na despensa, na cópia e na lista', async () => {
  const ref = h(ana, 'pantry', 'arroz-m');
  await assertSucceeds(setDoc(ref, pantry({ brand: 'Tio João, Camil', preferredBrand: 'Camil' })));
  await assertSucceeds(updateDoc(ref, { brand: deleteField() }));
  await assertSucceeds(setDoc(h(ana, 'pantry', 'nu'), { qty: 1, backup: { name: 'Arroz', brand: 'Camil', preferredBrand: 'Camil' } }));
  await assertSucceeds(setDoc(h(ana, 'list', 'm'), listItem({ brand: '' })));
  for (const bad of [{ brand: 5 }, { preferredBrand: 5 }, { brand: 'x'.repeat(201) }]) {
    await assertFails(setDoc(h(ana, 'pantry', 'y'), pantry(bad)));
  }
  await assertFails(setDoc(h(ana, 'list', 'y'), listItem({ brand: 5 })));
});

test('membro não mexe na lista de moradores por fora, nem apaga a casa', async () => {
  await assertFails(updateDoc(h(ana), { memberIds: ['ana'] }));
  await assertFails(updateDoc(h(ana), { members: { ana: 'Ana' } }));
  await assertFails(updateDoc(h(ana), { memberIds: arrayUnion('eve') }));
  await assertFails(join(ana, 'eve'));
  await assertFails(deleteDoc(h(ana)));
  await assertSucceeds(updateDoc(h(ana), { name: 'Lar', city: 'Pinhais' }));
});

test('despensa: retirada em lote, item apagado e tipos', async () => {
  const move = (db, uid, id, delta) => {
    const b = writeBatch(db);
    b.set(h(db, 'pantry', id), { qty: increment(delta), backup: pantry() }, { merge: true });
    b.set(doc(collection(db, 'houses', HOUSE, 'movements')), movement(uid, { delta }));
    return b.commit();
  };
  await Promise.all([move(ana, 'ana', 'arroz', -1), move(bia, 'bia', 'arroz', 5)]);
  assert.equal((await getDoc(h(ana, 'pantry', 'arroz'))).data().qty, 6);
  await assertSucceeds(deleteDoc(h(bia, 'pantry', 'arroz')));
  await assertSucceeds(move(ana, 'ana', 'arroz', 3));
  const back = (await getDoc(h(ana, 'pantry', 'arroz'))).data();
  assert.equal(back.qty, 3);
  assert.equal(back.backup.name, 'Arroz');
  await assertFails(setDoc(h(ana, 'pantry', 'x'), pantry({ qty: 'dois' })));
  await assertFails(setDoc(h(ana, 'pantry', 'x'), pantry({ name: '' })));
  await assertFails(setDoc(h(ana, 'pantry', 'x'), { qty: 1 }));
});

test('editar item que o outro celular apagou: qual erro o app recebe', async () => {
  // Não é 'not-found': as regras são avaliadas antes. O app conta com isso em
  // FirebaseHouseRepository._update para explicar que o item foi apagado.
  const code = (p) => p.then(() => 'ok', (e) => e.code);
  await deleteDoc(h(bia, 'list', 'leite'));
  await deleteDoc(h(bia, 'pantry', 'arroz'));
  assert.equal(await code(updateDoc(h(ana, 'list', 'leite'), { checked: true })), 'permission-denied');
  assert.equal(await code(updateDoc(h(ana, 'pantry', 'arroz'), { name: 'Y' })), 'permission-denied');
});

test('lista: marcar com valor pago e tipos', async () => {
  await assertSucceeds(updateDoc(h(bia, 'list', 'leite'), { checked: true, checkedByName: 'Bia', paidCents: 599 }));
  await assertFails(updateDoc(h(bia, 'list', 'leite'), { paidCents: 5.99 }));
  await assertFails(updateDoc(h(bia, 'list', 'leite'), { paidCents: -1 }));
  await assertFails(updateDoc(h(bia, 'list', 'leite'), { checked: 'sim' }));
});

test('compras e movimentos: só criar', async () => {
  for (const [c, id] of [['purchases', 'p0'], ['movements', 'm0']]) {
    await assertFails(deleteDoc(h(ana, c, id)));
  }
  await assertFails(updateDoc(h(ana, 'purchases', 'p0'), { totalCents: 1 }));
  await assertFails(setDoc(h(ana, 'purchases', 'p0'), purchase()));
  await assertFails(updateDoc(h(ana, 'movements', 'm0'), { delta: 9 }));
  await assertFails(setDoc(h(ana, 'movements', 'm1'), movement('bia'))); // em nome de outro
  await assertFails(setDoc(h(ana, 'movements', 'm1'), movement('ana', { type: 'x' })));
  await assertFails(setDoc(h(ana, 'purchases', 'p1'), purchase({ totalCents: 10.5 })));
  await assertFails(setDoc(h(ana, 'purchases', 'p1'), purchase({ items: 'x' })));
});

test('substituir compra: exige a marca e só acontece uma vez', async () => {
  const replace = (db, id, { replacesId = 'p0', mark = id, markOf = replacesId } = {}) => {
    const b = writeBatch(db);
    b.set(h(db, 'purchases', id), purchase({ replacesId }));
    if (mark) b.set(h(db, 'replaced', markOf), { purchaseId: mark });
    return b.commit();
  };
  await assertFails(replace(ana, 'c1', { mark: null }));
  await assertFails(replace(ana, 'c1', { mark: 'outra' }));
  await assertFails(replace(ana, 'c1', { markOf: 'p9' }));
  await assertFails(replace(ana, 'c1', { replacesId: 7, markOf: 'p0' }));
  await assertFails(replace(ana, 'c1', { replacesId: '', markOf: 'p0' }));
  await assertFails(replace(eve, 'c1'));
  await assertFails(setDoc(h(ana, 'replaced', 'p0'), { purchaseId: 'p0' }));
  await assertSucceeds(replace(ana, 'c1'));
  await assertFails(replace(bia, 'c1')); // mesmo cupom, mesmo id
  await assertFails(replace(bia, 'c2')); // mesmo cupom, outro id
  await assertFails(replace(ana, 'c4', { replacesId: 'recusada' })); // a original não existe
  await assertFails(deleteDoc(h(ana, 'replaced', 'p0')));
  await assertFails(getDoc(h(eve, 'replaced', 'p0')));
  await assertSucceeds(replace(bia, 'c3', { replacesId: 'c1' })); // corrigir a correção
});

test('item da lista: fecha uma vez só e o fechado não muda', async () => {
  const close = (db, id, items, over = {}) => {
    const b = writeBatch(db);
    b.set(h(db, 'purchases', id), purchase());
    for (const i of items) {
      b.set(h(db, 'list', i), { closedBy: id, closedAt: serverTimestamp(), ...over }, { merge: true });
    }
    return b.commit();
  };
  await setDoc(h(ana, 'list', 'pao'), listItem({ checked: true }));
  await assertFails(close(eve, 'x', ['leite']));
  await assertFails(close(ana, 'x', ['leite'], { closedAt: inHours(-24 * 40) }));
  await assertSucceeds(close(ana, 'c1', ['leite', 'sumiu'])); // 'sumiu' foi removido antes
  await assertFails(close(bia, 'c2', ['leite', 'pao']));
  await assertFails(close(bia, 'c3', ['sumiu']));
  const pao = (await getDoc(h(bia, 'list', 'pao'))).data();
  assert.equal(pao.checked, true);
  assert.equal(pao.closedBy, undefined);
  await assertSucceeds(close(bia, 'c4', ['pao']));
  await assertFails(updateDoc(h(bia, 'list', 'leite'), { checked: false }));
  await assertFails(updateDoc(h(bia, 'list', 'leite'), { closedBy: null }));
  await assertFails(setDoc(h(bia, 'list', 'leite'), listItem()));
  await assertFails(deleteDoc(h(bia, 'list', 'leite')));
  await assertFails(setDoc(h(ana, 'list', 'n'), { closedBy: 'c1', closedAt: serverTimestamp(), extra: 1 }));
});

test('item da lista: remover, desfazer e limpar os fechados há 30 dias', async () => {
  await assertSucceeds(deleteDoc(h(ana, 'list', 'leite')));
  await assertSucceeds(deleteDoc(h(bia, 'list', 'leite'))); // já removido
  await assertSucceeds(setDoc(h(ana, 'list', 'leite'), listItem()));
  await assertSucceeds(updateDoc(h(ana, 'list', 'leite'), { qty: increment(2) }));
  await env.withSecurityRulesDisabled(async (ctx) => {
    for (const [id, days] of [['velho', 31], ['novo', 29]]) {
      await setDoc(h(ctx.firestore(), 'list', id),
        { ...listItem(), closedBy: 'p0', closedAt: inHours(-24 * days) });
    }
  });
  await assertSucceeds(deleteDoc(h(ana, 'list', 'velho')));
  await assertFails(deleteDoc(h(ana, 'list', 'novo')));
});

test('fechar compra de 150 itens em um lote; repetir não muda nada', async () => {
  const close = (db, uid) => {
    const b = writeBatch(db);
    b.set(h(db, 'purchases', 'mensal'), purchase({ items: Array(150).fill({ name: 'x', qty: 1 }) }));
    for (let i = 0; i < 150; i++) {
      b.set(h(db, 'pantry', `i${i}`), { qty: increment(2), backup: pantry() }, { merge: true });
      b.set(h(db, 'movements', `mensal_i${i}`), movement(uid, { delta: 2, type: 'purchase' }));
      b.set(h(db, 'list', `l${i}`), { closedBy: 'mensal', closedAt: serverTimestamp() }, { merge: true });
    }
    return b.commit();
  };
  await assertSucceeds(close(ana, 'ana'));
  await assertFails(close(ana, 'ana'));
  await assertFails(close(bia, 'bia'));
  assert.equal((await getDoc(h(ana, 'pantry', 'i0'))).data().qty, 2);
  assert.equal((await getDoc(h(ana, 'pantry', 'i149'))).data().qty, 2);
});
