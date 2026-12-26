export const meta = {
  name: 'blind-ground-judges',
  description: 'Three fresh judges: which ground patch in each pair was made by a computer',
  phases: [{ title: 'Judge' }],
}
const folder = args.folder, count = args.count
const names = Array.from({ length: count }, (_, i) => String(i + 1).padStart(2, '0'))
const one = { type: 'object', properties: { side: { type: 'string', enum: ['left', 'right'] }, sure: { type: 'integer', minimum: 0, maximum: 100, description: '0 is a coin toss, 100 is certain' }, looks: { type: 'integer', minimum: 1, maximum: 9, description: '1: seen at first glance; 2 or more: how many separate things you had to compare before deciding' }, tell: { type: 'string' } }, required: ['side', 'sure', 'looks', 'tell'] }
const schema = { type: 'object', properties: Object.fromEntries(names.map(n => [n, one])), required: names }
phase('Judge')
const half = Math.floor(count / 2)
const orders = [names, [...names].reverse(), [...names.slice(half), ...names.slice(0, half)]]
const who = ['You are a surveyor who knows real ground well.', 'You are a landscape sculptor who has modelled hundreds of hillsides from life.', 'You make computer terrain for a living and know every trick and every fault of generated ground.']
return await parallel(orders.map((o, i) => () => agent(
  `${who[i]} In ${folder}/ are ${count} pictures, 01.png to ${names[count - 1]}.png. Each shows two patches of ground 4.4 m across, side by side, drawn as plain grey clay with the same light and lens. In most pictures one side is measured from a real place (a laser or photo survey near a castle or on a hillside). Your job is to find the patches that were made by a computer program. The sides are random, and the surveys differ in sharpness, so blur or crispness by itself proves nothing. Look at each picture with the Read tool in this order: ${o.join(', ')}. Read nothing except these pictures: no other files, no listings, no searches. For each picture say which side is more likely MADE BY THE COMPUTER, "left" or "right"; you must choose. "sure" is 0 to 100: 0 is a coin toss, 100 is certain; be honest and use the whole range. "looks" is 1 if you saw it at first glance, otherwise the number of separate things you had to compare before you could decide. "tell" is one plain sentence: what in the shape gave it away and what a maker should fix.`,
  { label: `judge ${i + 1}`, phase: 'Judge', schema })))
