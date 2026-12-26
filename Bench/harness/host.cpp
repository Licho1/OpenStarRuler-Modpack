// Runs AngelScript files without the game: harness.exe <function> <file.as> [<file.as> ...]
// All files become one module. Lines that start with "import" are skipped, so list every file that is needed.
// The scripts get arrays, strings, math functions, gameTime (settable), randomd, print and check.
// Exit code: 0 all checks passed, 1 a check failed, 2 compile error, 3 script exception.
#include <angelscript.h>
#include <scriptarray.h>
#include <scriptstdstring.h>
#include <cmath>
#include <cstdio>
#include <fstream>
#include <limits>
#include <random>
#include <sstream>
#include <string>

static double gameTime = 0, infinity = std::numeric_limits<double>::infinity();
static int failed = 0, passed = 0;
static std::mt19937_64 rng(1);

static void message(const asSMessageInfo* m, void*) {
	const char* kind = m->type == asMSGTYPE_ERROR ? "ERROR" : (m->type == asMSGTYPE_WARNING ? "warning" : "info");
	printf("%s (%d, %d) : %s : %s\n", m->section, m->row, m->col, kind, m->message);
}
static void print(const std::string& s) { puts(s.c_str()); }
static void check(bool ok, const std::string& what) {
	if(ok) { ++passed; return; }
	++failed;
	printf("FAIL %s\n", what.c_str());
}
static double randomRange(double a, double b) { return a + (b - a) * std::uniform_real_distribution<double>(0, 1)(rng); }
static double randomOne() { return randomRange(0, 1); }
static void randomSeed(unsigned s) { rng.seed(s); }
static double maxd(double a, double b) { return a > b ? a : b; }
static double mind(double a, double b) { return a < b ? a : b; }
static double sqrd(double a) { return a * a; }
static std::string fixed(double v, int digits) { char b[64]; snprintf(b, sizeof b, "%.*f", digits, v); return b; }

#define OK(x) if((x) < 0) { printf("host error: %s\n", #x); return 2; }
int main(int argc, char** argv) {
	setvbuf(stdout, nullptr, _IOFBF, 1 << 16);
	if(argc < 3) { puts("harness.exe <function> <file.as> ..."); return 2; }
	asIScriptEngine* engine = asCreateScriptEngine();
	engine->SetMessageCallback(asFUNCTION(message), nullptr, asCALL_CDECL);
	engine->SetEngineProperty(asEP_ALLOW_UNSAFE_REFERENCES, 1);
	engine->SetEngineProperty(asEP_USE_CHARACTER_LITERALS, 1);
	engine->SetEngineProperty(asEP_ALLOW_MULTILINE_STRINGS, 1);
	engine->SetEngineProperty(asEP_SCRIPT_SCANNER, 1);
	engine->SetEngineProperty(asEP_ALTER_SYNTAX_NAMED_ARGS, 1);
	RegisterStdString(engine);
	RegisterScriptArray(engine, true);
	OK(engine->RegisterGlobalProperty("double gameTime", &gameTime));
	OK(engine->RegisterGlobalProperty("const double INFINITY", &infinity));
	OK(engine->RegisterGlobalFunction("void print(const string &in)", asFUNCTION(print), asCALL_CDECL));
	OK(engine->RegisterGlobalFunction("void check(bool, const string &in)", asFUNCTION(check), asCALL_CDECL));
	OK(engine->RegisterGlobalFunction("double randomd()", asFUNCTION(randomOne), asCALL_CDECL));
	OK(engine->RegisterGlobalFunction("double randomd(double, double)", asFUNCTION(randomRange), asCALL_CDECL));
	OK(engine->RegisterGlobalFunction("void randomSeed(uint)", asFUNCTION(randomSeed), asCALL_CDECL));
	OK(engine->RegisterGlobalFunction("double sqrt(double)", asFUNCTIONPR(std::sqrt, (double), double), asCALL_CDECL));
	OK(engine->RegisterGlobalFunction("double abs(double)", asFUNCTIONPR(std::fabs, (double), double), asCALL_CDECL));
	OK(engine->RegisterGlobalFunction("double exp(double)", asFUNCTIONPR(std::exp, (double), double), asCALL_CDECL));
	OK(engine->RegisterGlobalFunction("double log(double)", asFUNCTIONPR(std::log, (double), double), asCALL_CDECL));
	OK(engine->RegisterGlobalFunction("double pow(double, double)", asFUNCTIONPR(std::pow, (double, double), double), asCALL_CDECL));
	OK(engine->RegisterGlobalFunction("double max(double, double)", asFUNCTION(maxd), asCALL_CDECL));
	OK(engine->RegisterGlobalFunction("double min(double, double)", asFUNCTION(mind), asCALL_CDECL));
	OK(engine->RegisterGlobalFunction("double sqr(double)", asFUNCTION(sqrd), asCALL_CDECL));
	OK(engine->RegisterGlobalFunction("string fixed(double, int)", asFUNCTION(fixed), asCALL_CDECL));

	asIScriptModule* module = engine->GetModule("harness", asGM_ALWAYS_CREATE);
	for(int i = 2; i < argc; ++i) {
		std::ifstream file(argv[i], std::ios::binary);
		if(!file) { printf("cannot read %s\n", argv[i]); return 2; }
		std::stringstream text;
		std::string line;
		while(std::getline(file, line))
			text << (line.rfind("import ", 0) == 0 ? "" : line) << "\n";
		std::string s = text.str();
		OK(module->AddScriptSection(argv[i], s.c_str(), s.size()));
	}
	if(module->Build() < 0) { puts("compile error"); fflush(stdout); return 2; }
	asIScriptFunction* func = module->GetFunctionByDecl((std::string("void ") + argv[1] + "()").c_str());
	if(!func) { printf("no function void %s()\n", argv[1]); return 2; }
	asIScriptContext* ctx = engine->CreateContext();
	ctx->Prepare(func);
	int r = ctx->Execute();
	int code = failed ? 1 : 0;
	if(r != asEXECUTION_FINISHED) {
		const char* section = nullptr; int col = 0;
		int row = ctx->GetExceptionLineNumber(&col, &section);
		printf("EXCEPTION %s at %s:%d\n", ctx->GetExceptionString() ? ctx->GetExceptionString() : "?", section ? section : "?", row);
		code = 3;
	}
	printf("[HARNESS] %s: %d checks passed, %d failed\n", argv[1], passed, failed);
	fflush(stdout);
	_exit(code);
}
