# Match payload pointer selection

For a match with a binder, select its payload type exactly when the arm binds by reference, storage is fixed, the enum has variable layout, the binding is a reference to a fixed variant and its enum instance and variant index both match. Preserve the previous path otherwise. Check the guard for arbitrary 32-bit instance and variant identifiers. Check field-relative equality separately with strict GCC and JIT execution against the expected output.
