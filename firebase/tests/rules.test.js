// Firestore security rules, tested against the local emulator. Run with `npm test`.
// IDs (I-R…) match Docs/SignInSyncSharing-TestPlan.md, section 3.2.
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';
import {
  assertFails, assertSucceeds, initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  collection, deleteDoc, doc, getDoc, getDocs, limit, query, serverTimestamp, setDoc, updateDoc, where,
} from 'firebase/firestore';

let env;
const folder = 'sharedFolders/goa';

// Hiren owns "Goa Trip 2026"; Priya is admin, Rahul can add links, Meera views.
const roles = { hiren: 'owner', priya: 'admin', rahul: 'contributor', meera: 'viewer' };

const as = (uid) => env.authenticatedContext(uid).firestore();
const stranger = () => as('stranger');
const newLink = (overrides = {}) => ({
  savedLinkUrl: 'https://booking.com/hotel',
  title: 'Goa Beach Resort',
  addedById: 'rahul',
  status: 'pending',
  createdAt: serverTimestamp(),
  ...overrides,
});

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-link-manager',
    firestore: { rules: readFileSync('firestore.rules', 'utf8') },
  });
});

after(async () => { await env.cleanup(); });

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, folder), {
      name: 'Goa Trip 2026', symbolName: 'airplane', colorName: 'teal', ownerId: 'hiren',
      requiresApproval: true, approvesNewPeople: false, roles, memberIds: Object.keys(roles),
      linkCount: 3, createdAt: new Date(), updatedAt: new Date(),
    });
    await setDoc(doc(db, `${folder}/links/approved`), { ...newLink({ addedById: 'priya', status: 'approved' }), createdAt: new Date() });
    await setDoc(doc(db, `${folder}/links/pending`), { ...newLink(), createdAt: new Date() });
    await setDoc(doc(db, `${folder}/links/rejected`), { ...newLink({ status: 'rejected' }), createdAt: new Date() });
    await setDoc(doc(db, `${folder}/members/rahul`), { displayName: 'Rahul', joinedAt: new Date() });
    await setDoc(doc(db, 'users/hiren/links/l1'), { savedLinkUrl: 'https://a.com', createdAt: new Date() });
  });
});

describe('personal data', () => {
  test('you can read and write your own links', async () => {
    await assertSucceeds(getDoc(doc(as('hiren'), 'users/hiren/links/l1')));
    await assertSucceeds(setDoc(doc(as('hiren'), 'users/hiren/links/l2'), { savedLinkUrl: 'https://b.com' }));
  });

  test('nobody else can read or write them', async () => {
    await assertFails(getDoc(doc(as('priya'), 'users/hiren/links/l1')));
    await assertFails(setDoc(doc(as('priya'), 'users/hiren/links/l9'), { savedLinkUrl: 'https://x.com' }));
    await assertFails(getDoc(doc(env.unauthenticatedContext().firestore(), 'users/hiren/links/l1')));
  });
});

describe('who can see a shared folder', () => {
  test('I-R1 a stranger cannot read the folder', async () => {
    await assertFails(getDoc(doc(stranger(), folder)));
  });

  test('I-R2 a stranger cannot list all folders', async () => {
    await assertFails(getDocs(collection(stranger(), 'sharedFolders')));
  });

  test('members find their folders with a memberIds query', async () => {
    const q = query(collection(as('meera'), 'sharedFolders'), where('memberIds', 'array-contains', 'meera'), limit(50));
    await assertSucceeds(getDocs(q));
  });

  test('I-R15 a member reads approved links', async () => {
    await assertSucceeds(getDoc(doc(as('meera'), `${folder}/links/approved`)));
  });

  test('pending links: author and moderators only', async () => {
    await assertSucceeds(getDoc(doc(as('rahul'), `${folder}/links/pending`)));
    await assertSucceeds(getDoc(doc(as('priya'), `${folder}/links/pending`)));
    await assertFails(getDoc(doc(as('meera'), `${folder}/links/pending`)));
  });

  test('rejected links: author only', async () => {
    await assertSucceeds(getDoc(doc(as('rahul'), `${folder}/links/rejected`)));
    await assertFails(getDoc(doc(as('hiren'), `${folder}/links/rejected`)));
  });

  test('I-R12 a contributor must ask only for what they may see', async () => {
    const links = collection(as('rahul'), `${folder}/links`);
    await assertFails(getDocs(query(links, limit(50))));
    await assertSucceeds(getDocs(query(links, where('status', '==', 'approved'), limit(50))));
    await assertSucceeds(getDocs(query(links, where('addedById', '==', 'rahul'), limit(50))));
  });

  test('the owner loads the approval queue', async () => {
    const links = collection(as('hiren'), `${folder}/links`);
    await assertSucceeds(getDocs(query(links, where('status', '==', 'pending'), limit(50))));
  });

  test('queries are capped at 100 results', async () => {
    const links = collection(as('hiren'), `${folder}/links`);
    await assertSucceeds(getDocs(query(links, where('status', '==', 'approved'), limit(100))));
    await assertFails(getDocs(query(links, where('status', '==', 'approved'), limit(101))));
  });

  test('even the owner cannot ask for every link at once', async () => {
    // Someone else's rejected links are private to them, so an unfiltered query is refused.
    await assertFails(getDocs(query(collection(as('hiren'), `${folder}/links`), limit(50))));
  });
});

describe('creating and changing a folder', () => {
  test('anyone signed in can create a folder they alone own', async () => {
    await assertSucceeds(setDoc(doc(as('neha'), 'sharedFolders/new'), {
      name: 'Recipes', symbolName: 'fork.knife', colorName: 'green', ownerId: 'neha',
      requiresApproval: true, approvesNewPeople: false, roles: { neha: 'owner' }, memberIds: ['neha'],
      linkCount: 0, createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    }));
  });

  test('nobody can create a folder that pulls someone else in', async () => {
    await assertFails(setDoc(doc(as('neha'), 'sharedFolders/new'), {
      name: 'Spam', ownerId: 'neha', requiresApproval: false, approvesNewPeople: false,
      roles: { neha: 'owner', hiren: 'viewer' }, memberIds: ['neha', 'hiren'], linkCount: 0,
      createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    }));
  });

  test('I-R3 a contributor cannot change roles or members', async () => {
    await assertFails(updateDoc(doc(as('rahul'), folder), { 'roles.rahul': 'admin' }));
    await assertFails(updateDoc(doc(as('rahul'), folder), { memberIds: [...Object.keys(roles), 'neha'] }));
  });

  test('even the owner changes roles only through the server', async () => {
    await assertFails(updateDoc(doc(as('hiren'), folder), { 'roles.rahul': 'admin' }));
  });

  test('only the owner changes folder settings', async () => {
    await assertSucceeds(updateDoc(doc(as('hiren'), folder), { name: 'Goa Trip', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(as('priya'), folder), { requiresApproval: false }));
  });

  test('nobody deletes a folder from the app', async () => {
    await assertFails(deleteDoc(doc(as('hiren'), folder)));
  });
});

describe('adding links', () => {
  test('I-R14 a contributor adds a pending link', async () => {
    await assertSucceeds(setDoc(doc(as('rahul'), `${folder}/links/new`), newLink()));
  });

  test('I-R4 a contributor cannot add an approved link', async () => {
    await assertFails(setDoc(doc(as('rahul'), `${folder}/links/new`), newLink({ status: 'approved' })));
  });

  test('the owner adds links already approved', async () => {
    await assertSucceeds(setDoc(doc(as('hiren'), `${folder}/links/new`), newLink({ addedById: 'hiren', status: 'approved' })));
  });

  test('I-R7 nobody adds a link in someone else\'s name', async () => {
    await assertFails(setDoc(doc(as('rahul'), `${folder}/links/new`), newLink({ addedById: 'hiren' })));
  });

  test('I-R8 a viewer cannot add links', async () => {
    await assertFails(setDoc(doc(as('meera'), `${folder}/links/new`), newLink({ addedById: 'meera' })));
  });

  test('a stranger cannot add links', async () => {
    await assertFails(setDoc(doc(stranger(), `${folder}/links/new`), newLink({ addedById: 'stranger' })));
  });

  test('I-R9 only web links are allowed', async () => {
    for (const savedLinkUrl of ['javascript:alert(1)', 'tel:12345', 'file:///etc/passwd', 'ftp://a.com']) {
      await assertFails(setDoc(doc(as('rahul'), `${folder}/links/new`), newLink({ savedLinkUrl })));
    }
  });

  test('I-R10 overlong titles and extra fields are rejected', async () => {
    await assertFails(setDoc(doc(as('rahul'), `${folder}/links/new`), newLink({ title: 'x'.repeat(301) })));
    await assertFails(setDoc(doc(as('rahul'), `${folder}/links/new`), newLink({ isFavorite: true })));
    await assertFails(setDoc(doc(as('rahul'), `${folder}/links/new`), newLink({ savedLinkUrl: `https://a.com/${'x'.repeat(2040)}` })));
  });

  test('the time comes from the server, not the phone', async () => {
    await assertFails(setDoc(doc(as('rahul'), `${folder}/links/new`), newLink({ createdAt: new Date('2020-01-01') })));
  });
});

describe('changing links', () => {
  test('I-R13 the owner approves a pending link', async () => {
    await assertSucceeds(updateDoc(doc(as('hiren'), `${folder}/links/pending`), { status: 'approved' }));
  });

  test('an admin rejects a pending link', async () => {
    await assertSucceeds(updateDoc(doc(as('priya'), `${folder}/links/pending`), { status: 'rejected' }));
  });

  test('I-R5 a contributor cannot approve their own link', async () => {
    await assertFails(updateDoc(doc(as('rahul'), `${folder}/links/pending`), { status: 'approved' }));
  });

  test('an approved link never goes back to pending', async () => {
    await assertFails(updateDoc(doc(as('hiren'), `${folder}/links/approved`), { status: 'pending' }));
  });

  test('I-R6 nobody changes a web address after it is added', async () => {
    await assertFails(updateDoc(doc(as('hiren'), `${folder}/links/approved`), { savedLinkUrl: 'https://phish.xyz' }));
    await assertFails(updateDoc(doc(as('rahul'), `${folder}/links/pending`), { savedLinkUrl: 'https://phish.xyz' }));
  });

  test('the author can rename their own link', async () => {
    await assertSucceeds(updateDoc(doc(as('rahul'), `${folder}/links/pending`), { title: 'Better title' }));
  });

  test('a contributor cannot rename someone else\'s link', async () => {
    await assertFails(updateDoc(doc(as('rahul'), `${folder}/links/approved`), { title: 'Mine now' }));
  });

  test('the author or a moderator can delete a link', async () => {
    await assertSucceeds(deleteDoc(doc(as('rahul'), `${folder}/links/pending`)));
    await assertSucceeds(deleteDoc(doc(as('priya'), `${folder}/links/approved`)));
  });

  test('a viewer cannot delete links', async () => {
    await assertFails(deleteDoc(doc(as('meera'), `${folder}/links/approved`)));
  });
});

describe('server-only data', () => {
  test('I-R11 the app never writes invites, members or join requests', async () => {
    await assertFails(setDoc(doc(as('hiren'), 'invites/abc'), { folderId: 'goa', role: 'admin' }));
    await assertFails(setDoc(doc(as('hiren'), `${folder}/members/neha`), { displayName: 'Neha' }));
    await assertFails(setDoc(doc(as('neha'), `${folder}/joinRequests/neha`), { displayName: 'Neha' }));
  });

  test('members can see who else is in the folder', async () => {
    await assertSucceeds(getDoc(doc(as('meera'), `${folder}/members/rahul`)));
    await assertFails(getDoc(doc(stranger(), `${folder}/members/rahul`)));
  });

  test('nobody reads invites from the app', async () => {
    await assertFails(getDoc(doc(as('hiren'), 'invites/abc')));
  });
});
