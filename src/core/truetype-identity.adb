package body Truetype.Identity
  with SPARK_Mode => On
is
   function Same_Face (A, B : Font) return Boolean is (A = B);
end Truetype.Identity;
