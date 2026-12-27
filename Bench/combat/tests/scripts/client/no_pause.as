// The defeat window of the human pauses the game, and a paused test game never ends
double lastSpeed = 1.0;
void tick(double time) {
	if(gameSpeed == 0)
		gameSpeed = lastSpeed;
	else
		lastSpeed = gameSpeed;
}
