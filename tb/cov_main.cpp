// cov_main.cpp — generic Verilator main that writes the coverage database.
// Build with:  -CFLAGS "-DTOPNAME=Vtb_core"
// Run with  :  ./Vtb_core ... +COVFILE=name.dat   (default coverage.dat)
#include <memory>
#include <string>
#define STR_(x) #x
#define STR(x) STR_(x)
#include STR(TOPNAME.h)
#include "verilated.h"
#include "verilated_cov.h"

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> ctx{new VerilatedContext};
    ctx->commandArgs(argc, argv);
    ctx->traceEverOn(true);
    const std::unique_ptr<TOPNAME> top{new TOPNAME{ctx.get(), "TOP"}};
    while (!ctx->gotFinish()) {
        top->eval();
        if (!top->eventsPending()) break;
        ctx->time(top->nextTimeSlot());
    }
    top->final();
    std::string file = "coverage.dat";
    std::string arg = ctx->commandArgsPlusMatch("COVFILE=");
    if (arg.size() > 9) file = arg.substr(9);
    ctx->coveragep()->write(file.c_str());
    return ctx->gotError() ? 1 : 0;
}
