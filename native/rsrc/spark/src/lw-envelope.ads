package Lw.Envelope with
  Pure,
  Always_Terminates
is

   Stream_At : constant := 4;
   Flags_At : constant := Stream_At + 1;
   Min_Len : constant := Stream_At + 2 + 4;
   Method_And_Window : constant U8 := 16#78#;
   Check_Modulus : constant := 31;
   Preset_Dictionary : constant U8 := 16#20#;
   Max_Declared : constant := 64 * 2 ** 20;
   Max_Expansion : constant := 1032;

   procedure Declared (Payload : Byte_Array; Is_Envelope : out Boolean; Len : out Big) with
     Pre => Payload'First = 0,
     Post => (if Is_Envelope then Len in 0 .. Max_Declared);

end Lw.Envelope;
