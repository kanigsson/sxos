--  Font identity includes the immutable buffer handle and its generation.
--  Reusing a storage slot cannot make a new face equal to a released one.
package Truetype.Identity with SPARK_Mode => On is
   function Same_Face (A, B : Font) return Boolean with Global => null;
end Truetype.Identity;
