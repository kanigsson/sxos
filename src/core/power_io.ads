with Interfaces; use Interfaces;

--  RTC/GPIO/time boundary. Reads are explicit side effects: each may observe
--  a new hardware state. Millisecond subtraction uses modular elapsed time.
package Power_IO
  with SPARK_Mode => On, Abstract_State => Device, Initializes => Device
is
   type Mark_Kind is (Resume, Off);
   function Milliseconds return Unsigned_64
     with Side_Effects, Global => (In_Out => Device);
   procedure Pause (Ms : Positive) with Global => (In_Out => Device);
   procedure Configure (From_Deep_Sleep, Cold_Boot : out Boolean)
     with Global => (In_Out => Device);
   function Button_Down return Boolean
     with Side_Effects, Global => (In_Out => Device);
   function Read_Mark (Kind : Mark_Kind) return Unsigned_32
     with Side_Effects, Global => (In_Out => Device);
   procedure Write_Mark (Kind : Mark_Kind; Value : Unsigned_32)
     with Global => (In_Out => Device);
   procedure Release_Pads with Global => (In_Out => Device);
   procedure Hold_Pads with Global => (In_Out => Device);
   procedure Prepare_Sleep with Global => (In_Out => Device);
   procedure Enter_Sleep
     with No_Return, Always_Terminates => False, Global => (In_Out => Device);
   procedure Log_Boot (Was_Off : Boolean) with Global => (In_Out => Device);
   procedure Log_Sleep (Off : Boolean) with Global => (In_Out => Device);
end Power_IO;
