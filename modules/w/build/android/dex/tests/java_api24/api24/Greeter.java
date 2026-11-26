package api24;

public interface Greeter {
    String name();

    default String greet() {
        return "hello " + name();
    }

    static Greeter of(final String name) {
        return () -> name;
    }
}
