with Lw.Rows;         use Lw.Rows;
with Lw.Store;        use Lw.Store;
with Lw.Types;        use Lw.Types;
with Lw.Maps;         use Lw.Maps;
with Lw.Type_Write;   use Lw.Type_Write;
with Lw.Flattened;    use Lw.Flattened;

package Lw.Data_Space with
  Always_Terminates
is

   Tag_Dfds : constant U32 := 16#4446_4453#;

   type Map_Flag is
     (Stored_Value0, Front_Panel_Operation, Unstored3, Chart_History, Member3_Stored, Member2_Stored,
      First_Member_Skipped, Unstored10, Unstored11, Has_Save_Data);

   Map_Flag_Bit : constant array (Map_Flag) of U32 :=
     [Stored_Value0 => 16#0001#, Front_Panel_Operation => 16#0004#, Unstored3 => 16#0008#,
      Chart_History => 16#0010#, Member3_Stored => 16#0020#, Member2_Stored => 16#0040#,
      First_Member_Skipped => 16#0200#, Unstored10 => 16#0400#, Unstored11 => 16#0800#,
      Has_Save_Data => 16#2000#];

   function Has (Flags : U32; F : Map_Flag) return Boolean is ((Flags and Map_Flag_Bit (F)) /= 0);

   type Outcome is (Undecoded, Decoded, No_Room);

   type Map_Context is record
      Map     : Type_Map_Row;
      Pool    : Type_Pool_Row;
      Version : U32;
   end record;

   procedure Decode
     (Data       : Bytes;
      Pool       : Bytes;
      Base       : Length;
      Section    : U32;
      M          : Map_Context;
      Entries    : Entry_Table;
      Types      : in out Type_Table;
      Words      : in out Word_Table;
      Texts      : in out Text_Table;
      Deviations : in out Deviation_Table;
      Pend_Row   : in out Lw.Words;
      Pend_At    : in out Lw.Words;
      Pend_End   : in out Lw.Words;
      Counts     : in out Tables;
      Steps      : in out Step_Count;
      Store      : in out Bytes;
      Where      : in out Region_Map;
      Row        : out Big;
      Stop_At    : out Big;
      Result     : out Outcome)
   with
     Pre  => Data'Length <= U32_Last - Base
       and then Fits_Tables (Counts, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End),
     Post => Fits_Tables (Counts, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Stop_At <= Data'Length;

   procedure Encode
     (Row    : Big;
      Pool   : Bytes;
      Store  : Bytes;
      Where  : Region_Map;
      Base   : Big;
      Target : in out Bytes;
      Marks  : in out Extent_Table;
      S      : in out Sink)
   with
     Pre  => Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording;

end Lw.Data_Space;
