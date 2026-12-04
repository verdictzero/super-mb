// Time and funding targets for a level, set from the bot's own playthrough so they can always
// be met: the goal is a share of the coins the bot picked up, the clock a multiple of its time.
export const RUN_CAP_SECONDS = 600; // a whole run (every act together) ends after this long
export function levelRules(botFrames, botCoins) {
  return {
    goal: Math.max(5, Math.floor((botCoins * 0.4) / 5) * 5),
    timeLimit: Math.max(45, Math.ceil(((botFrames / 60) * 2.5) / 10) * 10), // seconds
  };
}
