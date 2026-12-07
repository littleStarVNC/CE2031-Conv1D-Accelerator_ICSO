// Generic Verilator main for --timing testbenches; writes functional/SVA coverage on exit.
#include <verilated.h>
#include <verilated_cov.h>
#include VTOP_HEADER
int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> ctx{new VerilatedContext};
    ctx->commandArgs(argc, argv);
    ctx->randReset(0);
    const std::unique_ptr<VTOP> top{new VTOP{ctx.get(), "TOP"}};
    while (!ctx->gotFinish()) {
        top->eval();
        if (!top->eventsPending()) break;
        ctx->time(top->nextTimeSlot());
    }
    top->final();
#if VM_COVERAGE
    const char* f = getenv("COV_FILE");
    ctx->coveragep()->write(f ? f : "coverage.dat");
#endif
    return ctx->gotError() ? 1 : 0;
}
