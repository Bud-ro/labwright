with Lw.Rows;   use Lw.Rows;
with Lw.Build;  use Lw.Build;
with Lw.Store;  use Lw.Store;
with Lw.Types;  use Lw.Types;
with Lw.Typed;  use Lw.Typed;
with Lw.Type_Write; use Lw.Type_Write;
with Lw.Rules;  use Lw.Rules;

package Lw.Declared with
  Always_Terminates
is

   Version_Words : constant := 2;

   type Need_Table is array (Table_Id range T_File .. T_Fault) of Big;

   procedure Room (Sections : Section_Table; Opaques : Opaque_Table; Need : out Need_Table; Widest : out Big);

   procedure Convert
     (Sections   : in out Section_Table;
      Opaques    : in out Opaque_Table;
      Pool       : Bytes;
      Scratch    : in out Bytes;
      Echo       : in out Bytes;
      Types      : in out Type_Table;
      Words      : in out Word_Table;
      Texts      : in out Text_Table;
      Deviations : in out Deviation_Table;
      Pend_Row   : in out Lw.Words;
      Pend_At    : in out Lw.Words;
      Pend_End   : in out Lw.Words;
      Type_Dev   : in out Lw.Words;
      Pools      : in out Pool_Table;
      Faults     : in out Fault_Table;
      Dropped    : in out Bytes;
      Renumber   : in out Lw.Words;
      Store      : in out Bytes;
      Where      : in out Lw.Words;
      File_Kind  : U32;
      Inner      : Lw.Words;
      Version    : out Lw.Words;
      Counts     : in out Tables;
      Typed      : in out Typed_Counts;
      State      : in out Status)
   with
     Pre  => Pool'Length <= U32_Last and then Laid_Out (Store'Length, Where)
       and then Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length and then Pend_At'Length = Pend_Row'Length
       and then Pend_End'Length = Pend_Row'Length
       and then Typed.Pools <= Pools'Length and then Typed.Faults <= Faults'Length
       and then Typed.Opaques <= Opaques'Length and then Version'Length = Version_Words,
     Post => Laid_Out (Store'Length, Where)
       and then Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Typed.Pools <= Pools'Length and then Typed.Faults <= Faults'Length
       and then Typed.Opaques <= Opaques'Length;

   procedure Encode_Body
     (S_Row      : Section_Row;
      Pool       : Bytes;
      Words      : Word_Table;
      Texts      : Text_Table;
      Store      : Bytes;
      Where      : Lw.Words;
      Types      : Type_Table;
      Deviations : Deviation_Table;
      Type_Dev   : Lw.Words;
      Pools      : Pool_Table;
      Base       : Big;
      Target     : in out Bytes;
      Marks      : in out Extent_Table;
      S          : in out Sink)
   with
     Pre  => Sound (S, Marks) and then Laid_Out (Store'Length, Where),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording;

   procedure Validate
     (Sections   : Section_Table;
      Pool       : Bytes;
      Words      : Word_Table;
      Texts      : Text_Table;
      Store      : Bytes;
      Where      : Lw.Words;
      Types      : Type_Table;
      Deviations : Deviation_Table;
      Type_Dev   : Lw.Words;
      Pools      : Pool_Table;
      Refused    : out Boolean;
      Why        : out Refusal)
   with
     Pre => Laid_Out (Store'Length, Where);

   procedure Extents
     (Sections   : Section_Table;
      Pool       : Bytes;
      Words      : Word_Table;
      Texts      : Text_Table;
      Store      : Bytes;
      Where      : Lw.Words;
      Types      : Type_Table;
      Deviations : Deviation_Table;
      Type_Dev   : Lw.Words;
      Pools      : Pool_Table;
      Sec_At     : in out Lw.Words;
      Marks      : in out Extent_Table;
      Count      : in out Big;
      Ok         : out Boolean)
   with
     Pre  => Laid_Out (Store'Length, Where) and then Count in 0 .. Marks'Length,
     Post => Count in 0 .. Marks'Length;

end Lw.Declared;
