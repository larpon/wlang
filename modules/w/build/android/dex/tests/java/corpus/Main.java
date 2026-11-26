package corpus;

import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.function.BiFunction;
import java.util.function.Function;
import java.util.function.IntBinaryOperator;
import java.util.function.Supplier;

public class Main {
    @Retention(RetentionPolicy.RUNTIME)
    @interface Tag {
        String value();
        int level() default 1;
        Kind kind() default Kind.ONE;
        Class<?> type() default Object.class;
        String[] names() default {};
    }

    enum Kind {
        ONE, TWO, THREE;

        int weight() {
            switch (this) {
                case ONE: return 1;
                case TWO: return 20;
                default: return 300;
            }
        }
    }

    interface Shape {
        double area();
    }

    static final int CONST_INT = 123456;
    static final long CONST_LONG = 1234567890123L;
    static final String CONST_TEXT = "constant";
    static final double CONST_DOUBLE = 2.5;
    static final char CONST_CHAR = 'x';
    static final boolean CONST_BOOL = true;
    static int counter;
    static final int[] TABLE;

    static {
        TABLE = new int[16];
        for (int i = 0; i < TABLE.length; i++) {
            TABLE[i] = i * i;
        }
    }

    @Tag(value = "field", level = 3)
    long total;
    private final Object lock = new Object();
    private int value;

    Main(int value) {
        this.value = value;
    }

    static native int nativeCall(int x);

    static class Circle implements Shape {
        final double radius;

        Circle(double radius) {
            this.radius = radius;
        }

        public double area() {
            return Math.PI * radius * radius;
        }
    }

    class Inner {
        int get() {
            return value * 2;
        }
    }

    @Tag(value = "method", kind = Kind.TWO, type = String.class, names = {"a", "b"})
    static String switchString(String s) {
        switch (s) {
            case "alpha": return "A";
            case "beta": return "B";
            case "gamma": return "C";
            default: return "?";
        }
    }

    static int switchSparse(int x) {
        switch (x) {
            case -100: return 1;
            case 7: return 2;
            case 1000: return 3;
            case 100000: return 4;
            default: return 0;
        }
    }

    static int switchDense(int x) {
        switch (x) {
            case 1: return 10;
            case 2: return 20;
            case 3: return 30;
            case 4: return 40;
            case 5: return 50;
            default: return -1;
        }
    }

    static long longMath(long a, long b, int shift) {
        long r = a * b + (a / (b == 0 ? 1 : b)) - (a % 7);
        r ^= (r << shift) | (r >>> 3) | (r >> 2);
        return r + (a > b ? 1 : 0) + Long.compare(a, b);
    }

    static double doubleMath(double a, float f, int i) {
        double d = a * f / (i + 1) - (a % 3.0);
        float g = (float) d + f;
        if (d > g || Double.isNaN(d)) {
            return -d;
        }
        return d + g + (long) d + (int) f + (byte) i + (char) i + (short) i;
    }

    static int arrays(int n) {
        boolean[] flags = new boolean[n];
        byte[] bytes = new byte[n];
        char[] chars = new char[n];
        short[] shorts = new short[n];
        long[] longs = new long[n];
        float[] floats = new float[n];
        double[] doubles = new double[n];
        String[] strings = new String[n];
        int[][] grid = new int[n][n + 1];
        String[][][] cube = new String[2][3][];
        int sum = 0;
        for (int i = 0; i < n; i++) {
            flags[i] = (i & 1) == 0;
            bytes[i] = (byte) i;
            chars[i] = (char) ('a' + i);
            shorts[i] = (short) (i * 100);
            longs[i] += i;
            floats[i] = i / 2f;
            doubles[i] = i * 1.5;
            strings[i] = "s" + i;
            grid[i][i]++;
            sum += (flags[i] ? 1 : 0) + bytes[i] + chars[i] + shorts[i] + (int) longs[i] + (int) floats[i]
                + (int) doubles[i] + strings[i].length() + grid[i][i];
        }
        return sum + cube.length + cube[1].length + bytes.clone().length;
    }

    static String exceptions(int x) {
        StringBuilder sb = new StringBuilder();
        try {
            try {
                if (x == 0) {
                    throw new IllegalStateException("zero");
                }
                sb.append(10 / (x - 1));
            } catch (ArithmeticException | IllegalStateException e) {
                sb.append("caught:").append(e.getClass().getSimpleName());
            } finally {
                sb.append(";finally");
            }
            Object o = x > 5 ? "text" : Integer.valueOf(x);
            String s = (String) o;
            sb.append(s);
        } catch (ClassCastException e) {
            sb.append(";cce");
        } catch (Throwable t) {
            sb.append(";other");
        }
        return sb.toString();
    }

    synchronized int syncMethod(int x) {
        value += x;
        if (value > 100) {
            throw new RuntimeException("too big");
        }
        return value;
    }

    static synchronized void staticSync() {
        counter++;
    }

    int syncBlock(int x) {
        synchronized (lock) {
            value += x;
            if (x < 0) {
                return -1;
            }
        }
        return value;
    }

    static int lambdas(final int base, List<String> list) {
        final Main self = new Main(base);
        Function<Integer, Integer> add = v -> v + base;
        IntBinaryOperator mul = (a, b) -> a * b + base;
        Supplier<Main> make = () -> new Main(base * 2);
        BiFunction<Integer, Integer, Integer> sum = Integer::sum;
        Function<String, Integer> len = String::length;
        Function<Integer, Main> ctor = Main::new;
        Supplier<Integer> getter = self::getValue;
        Runnable run = () -> counter += self.value;
        run.run();
        list.add("zz");
        list.sort(Comparator.comparing(String::length).thenComparing(s -> s.charAt(0)));
        list.forEach(s -> counter += s.length());
        return add.apply(1) + mul.applyAsInt(2, 3) + make.get().value + sum.apply(4, 5) + len.apply("hello")
            + ctor.apply(7).value + getter.get();
    }

    int getValue() {
        return value;
    }

    static String concat(int i, long l, char c, double d, Object o, boolean b) {
        return "i=" + i + " l=" + l + " c=" + c + " d=" + d + " o=" + o + " b=" + b + " null=" + null;
    }

    static int dupForms(Main m, long[] la, int[] ia) {
        int x = m.value++;
        long y = la[0]++;
        int z = ia[1] += 5;
        long w = m.total += 3;
        return x + (int) y + z + (int) w + (++counter);
    }

    static Object checks(Object o) {
        if (o instanceof Shape) {
            return ((Shape) o).area();
        }
        if (o instanceof int[]) {
            return ((int[]) o).length;
        }
        return o == null ? "null" : o.toString();
    }

    static int loops(int n) {
        int i = 0;
        int acc = 0;
        outer:
        while (true) {
            for (int j = 0; j < n; j++) {
                if (j == i) {
                    continue outer;
                }
                acc += j;
                if (acc > 1000) {
                    break outer;
                }
            }
            i++;
            if (i > n) {
                break;
            }
            do {
                acc--;
            } while (acc % 3 != 0);
        }
        return acc;
    }

    static int manyLocals(int a) {
        int v0 = a, v1 = a + 1, v2 = a + 2, v3 = a + 3, v4 = a + 4, v5 = a + 5, v6 = a + 6, v7 = a + 7;
        long w0 = v0, w1 = v1, w2 = v2, w3 = v3, w4 = v4, w5 = v5, w6 = v6, w7 = v7;
        double d0 = w0, d1 = w1, d2 = w2, d3 = w3;
        int big = v0 + v1 + v2 + v3 + v4 + v5 + v6 + v7;
        big += 1000;
        big += 100000;
        Object[] objs = {v0, w1, d2, "x", null};
        return big + (int) (w0 * w1 + w2 * w3 + w4 * w5 + w6 * w7) + (int) (d0 + d1 + d2 + d3) + objs.length
            + inc(v0, v1, v2, v3, v4, v5, w0, w1, d0);
    }

    static int inc(int a, int b, int c, int d, int e, int f, long g, long h, double i) {
        return a + b + c + d + e + f + (int) (g + h + i);
    }

    public static void main(String[] args) {
        List<String> list = new ArrayList<>();
        list.add("ccc");
        list.add("a");
        Main m = new Main(3);
        StringBuilder out = new StringBuilder();
        out.append(Kind.TWO.weight()).append(' ').append(Kind.valueOf("THREE").ordinal()).append('\n');
        out.append(switchString("beta")).append(switchString("x")).append(switchSparse(1000))
            .append(switchDense(4)).append('\n');
        out.append(longMath(123456789L, 987L, 5)).append(' ').append(doubleMath(3.25, 1.5f, 4)).append('\n');
        out.append(arrays(5)).append(' ').append(exceptions(0)).append(' ').append(exceptions(1)).append(' ')
            .append(exceptions(9)).append(' ').append(exceptions(3)).append('\n');
        out.append(m.syncMethod(5)).append(' ').append(m.syncBlock(2)).append(' ').append(m.syncBlock(-2))
            .append('\n');
        try {
            m.syncMethod(1000);
        } catch (RuntimeException e) {
            out.append(e.getMessage()).append('\n');
        }
        staticSync();
        out.append(lambdas(4, list)).append(' ').append(list).append(' ').append(counter).append('\n');
        out.append(concat(1, 2L, 'c', 0.5, list, true)).append('\n');
        out.append(dupForms(m, new long[] {5}, new int[] {1, 2})).append(' ').append(m.total).append('\n');
        out.append(checks(new Circle(1.0))).append(' ').append(checks(new int[3])).append(' ').append(checks(null))
            .append('\n');
        out.append(loops(6)).append(' ').append(manyLocals(2)).append(' ').append(m.new Inner().get()).append('\n');
        out.append(CONST_INT + CONST_LONG).append(CONST_TEXT).append(CONST_DOUBLE).append(CONST_CHAR)
            .append(CONST_BOOL).append(TABLE[5]).append('\n');
        Shape anon = new Shape() {
            public double area() {
                return 42.0;
            }
        };
        out.append(anon.area()).append(' ').append(anon.getClass().getName()).append('\n');
        System.out.print(out);
    }
}
