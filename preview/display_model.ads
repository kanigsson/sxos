with Interfaces;

--  Host trace of commands and their data, including continuous-CS groups.
package Display_Model is
   subtype Byte is Interfaces.Unsigned_8;
   procedure Set_Variant (Value : Byte);
   function Variant return Byte;
   procedure Clear;
   procedure Command (Code : Byte);
   procedure Data (Value : Byte);
   procedure Select_Data;
   function Count return Natural;
   function Code (Event : Positive) return Byte;
   function Length (Event : Positive) return Natural;
   function Element (Event : Positive; Offset : Natural) return Byte;
   function Selections (Event : Positive) return Natural;
end Display_Model;
