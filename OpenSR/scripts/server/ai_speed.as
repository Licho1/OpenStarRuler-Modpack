from empire import ai_full_speed;

//By default the game gives the AI about four steps per real second at every game speed. At speed 10
//the AI then has ten times fewer decisions per game minute than at speed 1. With ai_full_speed the
//number of decisions follows the game time. The engine calls init() for new games and for loaded
//saves. The console command "ai_full_speed 0" switches it off until the next game or load.
void init() {
	ai_full_speed.value = 1.0;
}
