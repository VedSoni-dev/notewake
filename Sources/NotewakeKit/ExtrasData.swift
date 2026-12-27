/// The built-in recipes and note shapes. The Windows app ships the same list in windows/kit/src/extras.json.
let extrasJSON = #"""
{
 "recipes": [
  {
   "name": "Follow-up email",
   "prompt": "Write a short follow-up email from me to the people I met. First line: 'Subject: ' and a plain subject. Then a blank line and the email. Thank them in one line, list what was agreed, then who does what by when. Write as me: 'I' is me, 'you' is them. Friendly and plain, no filler, under 150 words. Sign off without a name.",
   "many": false
  },
  {
   "name": "Action items",
   "prompt": "List every action item as a bullet: who, what, and the deadline if one was said, with the time. Put mine first. Do not add anything nobody agreed to.",
   "many": false
  },
  {
   "name": "Decisions",
   "prompt": "List what was decided, one bullet each, with the reason if it was said. Then list what is still open.",
   "many": false
  },
  {
   "name": "Catch me up",
   "prompt": "I just joined or lost the thread. In at most six bullets, tell me what this is about, what has been settled and what is being discussed at the end.",
   "many": false
  },
  {
   "name": "What did I miss?",
   "prompt": "Compare my typed notes with what was said. List the important things I did not write down.",
   "many": false
  },
  {
   "name": "Explain it simply",
   "prompt": "Explain what was discussed to someone who was not there and does not know the field. Define any jargon that came up.",
   "many": false
  },
  {
   "name": "Coach me",
   "prompt": "Give me honest feedback on how I ran this conversation: what I did well, one moment I could have handled better with what I could have said, and a question I should have asked. Quote the moments.",
   "many": false
  },
  {
   "name": "Objections",
   "prompt": "List each concern or objection they raised, how I answered, and whether they seemed satisfied. Quote their words.",
   "many": false
  },
  {
   "name": "Best quotes",
   "prompt": "Pull the five most useful things the other side said, word for word, each with one line on why it matters.",
   "many": false
  },
  {
   "name": "Write a brief for the build",
   "prompt": "Turn this into a one-page product brief: the problem, who has it, what they asked for, what is out of scope, and open questions. Use only what was said.",
   "many": false
  },
  {
   "name": "Weekly recap",
   "prompt": "Write my weekly recap: what moved, what was decided, what is stuck, and what I should do next week. Name the meeting each point came from.",
   "many": true
  },
  {
   "name": "My open to-dos",
   "prompt": "List everything I agreed to do that is not marked done, grouped by meeting, with deadlines first.",
   "many": true
  },
  {
   "name": "What am I waiting on?",
   "prompt": "List what other people said they would do for me, who it was, and when they said it would be ready.",
   "many": true
  },
  {
   "name": "Themes",
   "prompt": "What keeps coming up across these meetings? Give up to five themes, each with which meetings mentioned it.",
   "many": true
  },
  {
   "name": "Plan my week",
   "prompt": "From these meetings, suggest what I should focus on next, in order, with the reason and any deadline that was said.",
   "many": true
  },
  {
   "name": "Feature requests",
   "prompt": "List every feature or change people asked for, who asked, and how many meetings it came up in.",
   "many": true
  }
 ],
 "shapes": [
  {
   "name": "General",
   "guide": "Group by topic."
  },
  {
   "name": "One-on-one",
   "guide": "Group into wins, worries, feedback and growth, using only the groups that came up."
  },
  {
   "name": "Customer call",
   "guide": "Group into their situation, what they need, objections, budget and timing, using only the groups that came up."
  },
  {
   "name": "Standup",
   "guide": "Group by person: what moved, what is next, what is stuck."
  },
  {
   "name": "Interview",
   "guide": "Group into background, strengths shown, concerns and questions they asked. Report what was said; do not recommend a hiring decision."
  },
  {
   "name": "Lecture",
   "guide": "Group by concept. Keep definitions, examples and anything flagged as important for a test."
  },
  {
   "name": "Sales discovery",
   "guide": "Group into the problem today, what it costs them, who decides, what they use now, budget, timing and next step, using only the groups that came up."
  },
  {
   "name": "User research",
   "guide": "Group into who they are, how they do it now, what frustrates them, workarounds and exact quotes, using only the groups that came up."
  },
  {
   "name": "Investor pitch",
   "guide": "Group into questions they asked, answers given, concerns, interest shown and next step, using only the groups that came up."
  },
  {
   "name": "Board meeting",
   "guide": "Group into numbers, decisions, risks, questions raised and follow-ups, using only the groups that came up."
  },
  {
   "name": "Project kickoff",
   "guide": "Group into goal, scope, out of scope, who owns what, dates and risks, using only the groups that came up."
  },
  {
   "name": "Weekly team meeting",
   "guide": "Group into progress, blockers, decisions and plans for next week, using only the groups that came up."
  },
  {
   "name": "Retrospective",
   "guide": "Group into what went well, what did not, why, and what will change, using only the groups that came up."
  },
  {
   "name": "Design review",
   "guide": "Group into what was shown, what worked, problems found, suggestions and what to change, using only the groups that came up."
  },
  {
   "name": "Brainstorm",
   "guide": "Group ideas that belong together. Mark any idea people clearly liked. Keep every distinct idea, even rough ones."
  },
  {
   "name": "Support call",
   "guide": "Group into the problem, steps already tried, cause found, fix and what was promised, using only the groups that came up."
  },
  {
   "name": "Coaching session",
   "guide": "Group into what is going on, what was realised, commitments and what to bring next time, using only the groups that came up."
  },
  {
   "name": "Vendor call",
   "guide": "Group into what they offer, price, terms, concerns and next step, using only the groups that came up."
  }
 ]
}
"""#
