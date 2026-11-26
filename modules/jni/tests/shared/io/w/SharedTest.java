package io.w;

public class SharedTest {
	static {
		System.loadLibrary("jni_shared_test");
	}

	public static native int add(int a, int b);

	public static native String greet(String name);

	public static void main(String[] args) {
		System.out.println(add(2, 3) + " " + greet("Java"));
	}
}
