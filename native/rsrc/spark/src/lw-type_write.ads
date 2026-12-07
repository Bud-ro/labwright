with Lw.Rows;  use Lw.Rows;
with Lw.Types; use Lw.Types;

package Lw.Type_Write with
  Pure,
  Always_Terminates
is

   Pos_Cap : constant := 2 ** 40;

   type Sink is record
      Pos        : Big;
      Ok         : Boolean;
      Writing    : Boolean;
      Recording  : Boolean;
      Mark_Count : Big;
   end record;

   function Sound (S : Sink; Marks : Extent_Array) return Boolean is
     (Marks'First = 0 and then S.Pos in 0 .. Pos_Cap and then S.Mark_Count in 0 .. Marks'Length);

   procedure Put (Target : in out Byte_Array; S : in out Sink; Value : U8) with
     Pre  => S.Pos in 0 .. Pos_Cap,
     Post => S.Pos in 0 .. Pos_Cap and then S.Mark_Count = S'Old.Mark_Count and then S.Recording = S'Old.Recording
       and then S.Writing = S'Old.Writing;

   procedure Put16 (Target : in out Byte_Array; S : in out Sink; Value : U32) with
     Pre  => S.Pos in 0 .. Pos_Cap,
     Post => S.Pos in 0 .. Pos_Cap and then S.Mark_Count = S'Old.Mark_Count and then S.Recording = S'Old.Recording
       and then S.Writing = S'Old.Writing;

   procedure Put32 (Target : in out Byte_Array; S : in out Sink; Value : U32) with
     Pre  => S.Pos in 0 .. Pos_Cap,
     Post => S.Pos in 0 .. Pos_Cap and then S.Mark_Count = S'Old.Mark_Count and then S.Recording = S'Old.Recording
       and then S.Writing = S'Old.Writing;

   procedure Put_Span (Target : in out Byte_Array; S : in out Sink; Pool : Byte_Array; From : Span) with
     Pre  => Pool'First = 0 and then S.Pos in 0 .. Pos_Cap,
     Post => S.Pos in 0 .. Pos_Cap and then S.Mark_Count = S'Old.Mark_Count and then S.Recording = S'Old.Recording
       and then S.Writing = S'Old.Writing;

   procedure Mark
     (Marks : in out Extent_Array; S : in out Sink; Base : Big; T : Table_Id; Row : Big; Start : Big; Len : Big)
   with
     Pre  => Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Pos = S'Old.Pos and then S.Writing = S'Old.Writing
       and then S.Recording = S'Old.Recording;

   procedure Mark_Field
     (Marks : in out Extent_Array; S : in out Sink; Base : Big; T : Table_Id; Field : Natural; Row : Big; Start : Big;
      Len   : Big)
   with
     Pre  => Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Pos = S'Old.Pos and then S.Writing = S'Old.Writing
       and then S.Recording = S'Old.Recording;

   procedure Encode_Descriptor
     (Types      : Type_Array;
      Words      : Word_Array;
      Texts      : Text_Array;
      Pool       : Byte_Array;
      Deviations : Deviation_Array;
      Type_Dev   : U32_Array;
      Row        : Big;
      Form       : Grammar;
      Depth      : Big;
      Base       : Big;
      Target     : in out Byte_Array;
      Marks      : in out Extent_Array;
      S          : in out Sink)
   with
     Pre                => Types'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Pool'First = 0
       and then Deviations'First = 0 and then Type_Dev'First = 0 and then Sound (S, Marks)
       and then Depth in 0 .. Types'Length,
     Post               => Sound (S, Marks),
     Subprogram_Variant => (Decreases => Types'Length - Depth);

   procedure Encode_Pool
     (Types      : Type_Array;
      Words      : Word_Array;
      Texts      : Text_Array;
      Pool       : Byte_Array;
      Deviations : Deviation_Array;
      Type_Dev   : U32_Array;
      Head       : Type_Pool_Row;
      Base       : Big;
      Target     : in out Byte_Array;
      Marks      : in out Extent_Array;
      S          : in out Sink)
   with
     Pre  => Types'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Pool'First = 0
       and then Deviations'First = 0 and then Type_Dev'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks);

   procedure Encode_Run
     (Types      : Type_Array;
      Words      : Word_Array;
      Texts      : Text_Array;
      Pool       : Byte_Array;
      Deviations : Deviation_Array;
      Type_Dev   : U32_Array;
      First      : Big;
      Count      : Big;
      Form       : Grammar;
      Base       : Big;
      Target     : in out Byte_Array;
      Marks      : in out Extent_Array;
      S          : in out Sink)
   with
     Pre  => Types'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Pool'First = 0
       and then Deviations'First = 0 and then Type_Dev'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks);

   procedure Encode_Words16
     (Words  : Word_Array;
      First  : Big;
      Count  : Big;
      Base   : Big;
      Target : in out Byte_Array;
      Marks  : in out Extent_Array;
      S      : in out Sink)
   with
     Pre  => Words'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks);

end Lw.Type_Write;
