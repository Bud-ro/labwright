with Lw.Rows;   use Lw.Rows;
with Lw.Build;  use Lw.Build;
with Lw.Store;  use Lw.Store;
with Lw.Types;  use Lw.Types;
with Lw.Typed;  use Lw.Typed;
with Lw.Maps;   use Lw.Maps;
with Lw.Type_Write; use Lw.Type_Write;

package Lw.Declared with
  Always_Terminates
is

   Version_Words : constant := 2;

   type Need_Table is array (Table_Id range T_File .. T_Fault) of Big;

   procedure Room (Sections : Section_Array; Opaques : Opaque_Array; Need : out Need_Table; Widest : out Big) with
     Pre => Sections'First = 0 and then Opaques'First = 0,
     Post => (for all T in Need_Table'Range => Need (T) in 0 .. U32_Last) and then Widest in 0 .. U32_Last;

   procedure Convert
     (Sections   : in out Section_Array;
      Opaques    : in out Opaque_Array;
      Pool       : Byte_Array;
      Scratch    : in out Byte_Array;
      Echo       : in out Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Type_Dev   : in out U32_Array;
      Pools      : in out Pool_Array;
      Maps       : Map_Array;
      Entries    : Entry_Array;
      Faults     : in out Fault_Array;
      Dropped    : in out Byte_Array;
      Renumber   : in out U32_Array;
      Store      : in out Byte_Array;
      Where      : in out Region_Map;
      File_Kind  : U32;
      Inner      : U32_Array;
      Version    : out U32_Array;
      Counts     : in out Tables;
      Typed      : in out Typed_Counts;
      State      : in out Status)
   with
     Pre  => Sections'First = 0 and then Opaques'First = 0 and then Pool'First = 0 and then Scratch'First = 0
       and then Echo'First = 0 and then Types'First = 0 and then Words'First = 0 and then Texts'First = 0
       and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0 and then Maps'First = 0
       and then Entries'First = 0 and then Faults'First = 0 and then Dropped'First = 0 and then Renumber'First = 0
       and then Store'First = 0 and then Inner'First = 0 and then Pool'Length <= U32_Last
       and then Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length and then Pend_At'Length = Pend_Row'Length
       and then Pend_End'Length = Pend_Row'Length
       and then Typed.Pools <= Pools'Length and then Typed.Faults <= Faults'Length
       and then Typed.Maps <= Maps'Length and then Typed.Entries <= Entries'Length
       and then Typed.Opaques <= Opaques'Length and then Version'Length = Version_Words,
     Post => Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Typed.Pools <= Pools'Length and then Typed.Faults <= Faults'Length
       and then Typed.Opaques <= Opaques'Length;

   procedure Encode_Body
     (S_Row      : Section_Row;
      Pool       : Byte_Array;
      Words      : Word_Array;
      Texts      : Text_Array;
      Store      : Byte_Array;
      Where      : Region_Map;
      Types      : Type_Array;
      Deviations : Deviation_Array;
      Type_Dev   : U32_Array;
      Pools      : Pool_Array;
      Base       : Big;
      Target     : in out Byte_Array;
      Marks      : in out Extent_Array;
      S          : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Store'First = 0
       and then Types'First = 0 and then Deviations'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0
       and then Target'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording;

   procedure Extents
     (Sections   : Section_Array;
      Pool       : Byte_Array;
      Words      : Word_Array;
      Texts      : Text_Array;
      Store      : Byte_Array;
      Where      : Region_Map;
      Types      : Type_Array;
      Deviations : Deviation_Array;
      Type_Dev   : U32_Array;
      Pools      : Pool_Array;
      Sec_At     : in out U32_Array;
      Marks      : in out Extent_Array;
      Count      : in out Big;
      Ok         : out Boolean)
   with
     Pre  => Sections'First = 0 and then Pool'First = 0 and then Words'First = 0 and then Texts'First = 0
       and then Store'First = 0 and then Types'First = 0 and then Deviations'First = 0 and then Type_Dev'First = 0
       and then Pools'First = 0 and then Sec_At'First = 0 and then Marks'First = 0
       and then Count in 0 .. Marks'Length,
     Post => Count in 0 .. Marks'Length;

end Lw.Declared;
