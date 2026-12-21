// bp_main.cpp — custom Verilator main for tb_bp (needed so coverage.dat is written).
// Built by `make bp_unit` (--cc --exe --build --coverage).
#include <memory>
#include "Vtb_bp.h"
#include "verilated.h"
#include "verilated_cov.h"

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> ctx{new VerilatedContext};
    ctx->commandArgs(argc, argv);
    ctx->traceEverOn(true);                       // enables $dumpfile/$dumpvars in tb_bp
    const std::unique_ptr<Vtb_bp> top{new Vtb_bp{ctx.get(), "TOP"}};

    while (!ctx->gotFinish()) {
        top->eval();
        if (!top->eventsPending()) break;
        ctx->time(top->nextTimeSlot());
    }
    top->final();
    ctx->coveragep()->write("coverage.dat");      // consumed by verilator_coverage
    return ctx->gotError() ? 1 : 0;
}
