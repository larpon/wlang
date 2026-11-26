package io.w;

public class JniTest {
	public static int counter = 0;
	public int value;

	public JniTest(int value) {
		this.value = value;
	}

	public static boolean not(boolean b) {
		return !b;
	}

	public static byte addByte(byte a, byte b) {
		return (byte) (a + b);
	}

	public static char nextChar(char c) {
		return (char) (c + 1);
	}

	public static short mulShort(short a, short b) {
		return (short) (a * b);
	}

	public static int addInt(int a, int b) {
		return a + b;
	}

	public static long addLong(long a, long b) {
		return a + b;
	}

	public static float mulFloat(float a, float b) {
		return a * b;
	}

	public static double mulDouble(double a, double b) {
		return a * b;
	}

	public static double mixed(int a, float b, double c, long d, boolean e, String f) {
		return a + b + c + d + (e ? 1 : 0) + f.length();
	}

	public static void touch() {
		counter++;
	}

	public static String echo(String s) {
		return s;
	}

	public static String concat(String a, String b) {
		return a + b;
	}

	public static int length(String s) {
		return s.length();
	}

	public static int codePoint(String s, int i) {
		return s.codePointAt(i);
	}

	public static Object make(int value) {
		return new JniTest(value);
	}

	public static JniTest makeTyped(int value) {
		return new JniTest(value);
	}

	public static String nothing() {
		return null;
	}

	public int getValue() {
		return value;
	}

	public int addTo(int x) {
		return value + x;
	}

	public static int fail(String message) {
		throw new IllegalStateException(message);
	}

	public static int[] range(int n) {
		int[] a = new int[n];
		for (int i = 0; i < n; i++) {
			a[i] = i;
		}
		return a;
	}

	public static long sum(int[] a) {
		long s = 0;
		for (int x : a) {
			s += x;
		}
		return s;
	}

	public static long sumBuffer(java.nio.ByteBuffer b) {
		long s = 0;
		for (int i = 0; i < b.capacity(); i++) {
			s += b.get(i);
		}
		return s;
	}

	public static native int nativeAdd(int a, int b);

	public static native double nativeScale(double x, float f);

	public static native int nativeLength(String s);

	public static native void nativeTouch();

	public static int callNativeAdd(int a, int b) {
		return nativeAdd(a, b);
	}

	public static double callNativeScale(double x, float f) {
		return nativeScale(x, f);
	}

	public static int callNativeLength(String s) {
		return nativeLength(s);
	}

	public static void callNativeTouch() {
		nativeTouch();
	}
}
