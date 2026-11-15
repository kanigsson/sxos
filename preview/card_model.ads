with Interfaces;
package Card_Model is
   Attempts, Cycles, Reads : Natural := 0;
   Succeed_On : Natural := 1;
   Capacity : Interfaces.Unsigned_64 := 16;
   Fail_Read : Boolean := False;
   Use_Image : Boolean := False;
end Card_Model;
