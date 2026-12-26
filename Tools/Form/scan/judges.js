export const meta = {
  name: 'blind-castle-judges',
  description: 'Three fresh judges say which picture in each pair shows our made castle and which a real scan, with how sure they are',
  phases: [{ title: 'Judge' }],
}
const { folder, count, what, note = '', wave = 3 } = args
const names = Array.from({ length: count }, (_, i) => String(i + 1).padStart(2, '0'))
const one = { type: 'object', properties: { side: { type: 'string', enum: ['left', 'right'] }, sure: { type: 'integer', minimum: 0, maximum: 100, description: '0 is a coin toss, 100 is certain' }, looks: { type: 'integer', minimum: 1, maximum: 9, description: '1: seen at first glance; otherwise how many separate things you had to compare before deciding' }, tell: { type: 'string' }, fix: { type: 'string' } }, required: ['side', 'sure', 'looks', 'tell', 'fix'] }
const schema = { type: 'object', properties: { ...Object.fromEntries(names.map(n => [n, one])), worst: { type: 'array', items: { type: 'string' }, description: 'the three faults that gave most pairs away, worst first' } }, required: [...names, 'worst'] }
phase('Judge')
const half = Math.floor(count / 2)
const orders = [names, [...names].reverse(), [...names.slice(half), ...names.slice(0, half)]]
const who = ['You are a building surveyor who has measured many old castles and the rock they stand on.', 'You are a sculptor and stonemason who has worked on castle repairs and carved rock from life.', 'You build computer worlds for films and know every fault of made castles, cliffs and ground.']
const jobs = orders.map((o, i) => () => agent(
  `${who[i]} In ${folder}/ are ${count} pictures, 01.png to ${names[count - 1]}.png. Each shows two views of about the same kind of thing (${what}), side by side, drawn as plain grey clay with the same light, lens and distance. At least one side of every picture is measured from a real place (a laser or photo survey of a castle or a mountainside). Your job is to find the views that were made by a computer program. The sides are random. The made castle is lived in and kept up, and so are the real walls shown, so being whole or tidy proves nothing. The surveys differ in sharpness, so blur, crispness or small survey faults (specks, thin holes) prove nothing either. ${note}Judge the shape: does it look as if it was built, worn, broken and grown over by real causes? Look at each picture with the Read tool in this order: ${o.join(', ')}. Read nothing except these pictures: no other files, no listings, no searches. For each picture give "side": which side is more likely MADE BY THE COMPUTER, "left" or "right"; you must choose. "sure": 0 to 100, where 0 is a coin toss and 100 is certain; be honest and use the whole range. "looks": 1 if you saw it at first glance, otherwise the number of separate things you had to compare before you could decide. "tell": in one plain sentence, what in the shape gave it away. "fix": what the maker should change, in plain words with sizes. In "worst" give the three faults that gave most pairs away.`,
  { label: `judge ${i + 1}`, phase: 'Judge', schema }))
const first = await parallel(jobs.slice(0, wave))
return [...first, ...(wave < 3 ? await parallel(jobs.slice(wave)) : [])]
