with Bytes;

--  Synchronous GT911 hardware boundary. The selected bus session stays
--  exclusive between Begin_Report and End_Report. Reads always initialize
--  their output, including on failure, and never retain a buffer address.
package Touch_IO
  with SPARK_Mode => On, Abstract_State => Device,
       Initializes => Device, Initial_Condition => not Selected
is
   subtype Address is Bytes.Byte range 1 .. 127;
   subtype Point_Bytes is Bytes.Byte_Array (0 .. 7);
   function Selected return Boolean with Global => Device;
   procedure Configure
     with Global => (In_Out => Device), Pre => not Selected,
          Post => not Selected;
   procedure Reset (Int_Level : Boolean)
     with Global => (In_Out => Device), Pre => not Selected,
          Post => not Selected;
   procedure Probe (Addr : Address; OK : out Boolean)
     with Global => (In_Out => Device), Pre => not Selected,
          Post => not Selected;
   procedure Log_Found (Addr : Bytes.Byte)
     with Global => (In_Out => Device), Pre => not Selected,
          Post => not Selected;
   procedure Begin_Report
     with Global => (In_Out => Device), Pre => not Selected,
          Post => Selected;
   procedure End_Report
     with Global => (In_Out => Device), Pre => Selected,
          Post => not Selected;
   procedure Read_Status (Addr : Address; Value : out Bytes.Byte; OK : out Boolean)
     with Global => (In_Out => Device), Pre => Selected, Post => Selected;
   procedure Read_Point (Addr : Address; Value : out Point_Bytes; OK : out Boolean)
     with Global => (In_Out => Device), Pre => Selected, Post => Selected;
   procedure Acknowledge (Addr : Address)
     with Global => (In_Out => Device), Pre => Selected, Post => Selected;
end Touch_IO;
