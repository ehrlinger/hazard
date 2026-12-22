/*
 * tests/unit/test_umstop.c
 *
 * UMSTOP()'s consecutive-maximum-step stop (trmcod = 5), after Dennis
 * and Schnabel: count the maximum-length steps taken in a row and stop
 * on the fifth.  The count was never incremented before #54, so the stop
 * could not fire.
 */

#include "test_harness.h"
#include "common.h"
#include "umstop.h"

/* consec sits between two guards: *consec++ moved the pointer, and an
 * 8-byte store to it (#47) would overwrite its neighbour. */
static int cell[3];

/* One UMSTOP call at a point that meets no other stopping rule: the
 * gradient is large, the step is large and the iteration limit is far. */
static int step(logical maxtkn, int iret, int itrcnt)
{
    double xc[1] = {1.0}, xplus[1] = {2.0}, gplus[1] = {1.0}, sx[1] = {1.0};
    int trmcod = -99;

    UMSTOP(xc, xplus, gplus, sx, 1.0, 1.0, 1e-6, 1e-8, iret, itrcnt, 50,
           &trmcod, &cell[1], maxtkn, 1);
    return trmcod;
}

static void reset(void)
{
    cell[0] = 111;
    cell[1] = 0;
    cell[2] = 222;
}

static void test_stops_on_fifth(void)
{
    int k;

    reset();
    for (k = 1; k <= 4; k++) {
        ASSERT_EQ_INT(step(TRUE, 0, k), 0);
        ASSERT_EQ_INT(cell[1], k);
    }
    ASSERT_EQ_INT(step(TRUE, 0, 5), 5);
    ASSERT_EQ_INT(cell[0], 111);
    ASSERT_EQ_INT(cell[2], 222);
}

static void test_shorter_step_restarts_count(void)
{
    int k;

    reset();
    for (k = 1; k <= 4; k++)
        ASSERT_EQ_INT(step(TRUE, 0, k), 0);
    ASSERT_EQ_INT(step(FALSE, 0, 5), 0);
    ASSERT_EQ_INT(cell[1], 0);
    for (k = 1; k <= 4; k++)
        ASSERT_EQ_INT(step(TRUE, 0, 5 + k), 0);
    ASSERT_EQ_INT(step(TRUE, 0, 10), 5);
}

/* A failed line search and the iteration limit still come first. */
static void test_other_stops_take_precedence(void)
{
    reset();
    cell[1] = 4;
    ASSERT_EQ_INT(step(TRUE, 1, 1), 3);
    ASSERT_EQ_INT(step(TRUE, 0, 50), 4);
    ASSERT_EQ_INT(cell[1], 4);
}

int main(void)
{
    RUN_TEST(test_stops_on_fifth);
    RUN_TEST(test_shorter_step_restarts_count);
    RUN_TEST(test_other_stops_take_precedence);
    print_test_results();
    return test_exit_code();
}
