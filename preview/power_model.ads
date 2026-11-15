with Interfaces; use Interfaces;
with Power_IO;
package Power_Model is
   type Mark_Array is array (Power_IO.Mark_Kind) of Unsigned_32;
   Marks : Mark_Array := (others => 0);
   Now : Unsigned_64 := 0;
   type Wake_Cause is (Power_On, Button_Wake, Other_Reset);
   Wake : Wake_Cause := Power_On;
   Default_Down : Boolean := False;
   type Buttons is array (Positive range 1 .. 256) of Boolean;
   Script : Buttons := (others => False);
   Script_Length : Natural := 0;
   Reads, Released, Held, Prepared, Slept : Natural := 0;
   Slept_Event : exception;
   procedure Reset;
end Power_Model;
