with Lw.Row_Places; use Lw.Row_Places;
with Lw.Build;      use Lw.Build;

package body Lw.Data_Space is

   subtype Member_Count is Natural range 0 .. 3;

   type Member_Array is array (1 .. 3) of U32;

   type Member_List is record
      Count : Member_Count;
      Items : Member_Array;
   end record;

   function Special_Members (Flags : U32; V : Version) return Member_List is
     (if Has (Flags, Front_Panel_Operation) then
        (Count => 1, Items => [(if At_Least (V, Operation_Later) then 1 else 2), 0, 0])
      elsif Has (Flags, Chart_History) then (Count => 3, Items => [1, 2, 3])
      elsif Has (Flags, Member3_Stored) then (Count => 1, Items => [3, 0, 0])
      elsif Has (Flags, Member2_Stored) then (Count => 1, Items => [2, 0, 0])
      else (Count => 0, Items => [0, 0, 0]));

   procedure Members_End
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      T          : Type_Row;
      Flags      : U32;
      Start      : Big;
      Finish     : out Big)
   with
     Pre  => Data'First = 0 and then Pool'First = 0 and then Types'First = 0 and then Words'First = 0
       and then Texts'First = 0 and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0
       and then Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Ready (W) and then Start in 0 .. Data'Length,
     Post => Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Finish in 0 .. Data'Length
   is
      List   : constant Member_List := Special_Members (Flags, C.Saved);
      Skip   : Boolean := Has (Flags, First_Member_Skipped);
      At_Pos : Big := Start;
      Slot   : Big;
      Row    : Big;
   begin
      for K in 1 .. List.Count loop
         pragma Loop_Invariant (Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
                                and then Ready (W) and then At_Pos in 0 .. Data'Length);
         if List.Items (K) < T.Words_Count then
            if Skip then
               Skip := False;
            else
               Slot := Big (T.Words_First) + Big (List.Items (K));
               if Slot >= W.Counts.Word_Count then
                  Fail (W.F, Data'Length, At_Pos);
                  exit;
               end if;
               Member (C.Pooled, Words (Slot).Value, Data'Length, At_Pos, W.F, Row);
               exit when W.F.Failed;
               Value_End (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, C.Pooled,
                          Row, At_Pos, 0, At_Pos);
               exit when not Ready (W);
            end if;
         end if;
      end loop;
      Finish := At_Pos;
   end Members_End;

   procedure Entry_Step
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      E          : Type_Map_Entry_Row;
      Indexed    : Boolean;
      Start      : Big;
      Next       : out Big;
      Has_Slot   : out Boolean)
   with
     Pre  => Data'First = 0 and then Pool'First = 0 and then Types'First = 0 and then Words'First = 0
       and then Texts'First = 0 and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0
       and then Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Ready (W) and then Start in 0 .. Data'Length,
     Post => Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Next in 0 .. Data'Length
   is
      Index : U32 := E.Type_Index;
      Slot  : Big;
      Row   : Big;
      T     : Type_Row;
   begin
      Next := Start;
      Has_Slot := False;
      if Has (E.Flags, Unstored3) or else Has (E.Flags, Unstored10) or else Has (E.Flags, Unstored11) then
         return;
      end if;
      if Indexed then
         if not C.Top_Known or else Index = 0 or else Big (Index) > C.Top_Count then
            Fail (W.F, Data'Length, Start);
            return;
         end if;
         Slot := C.Top_First + Big (Index) - 1;
         if Slot >= W.Counts.Word_Count then
            Fail (W.F, Data'Length, Start);
            return;
         end if;
         Index := Words (Slot).Value;
      end if;
      Member (C.Pooled, Index, Data'Length, Start, W.F, Row);
      if W.F.Failed then
         return;
      end if;
      if Has (E.Flags, Has_Save_Data) or else Has (E.Flags, Stored_Value0) then
         Value_End (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, C.Pooled, Row, Start,
                    0, Next);
         Has_Slot := True;
         return;
      end if;
      if Row >= W.Counts.Type_Count then
         Fail (W.F, Data'Length, Start);
         return;
      end if;
      T := Types (Row);
      if T.Shape = Code (Cluster) then
         Members_End (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, T, E.Flags, Start,
                      Next);
      end if;
   end Entry_Step;

   procedure Decode
     (Data       : Byte_Array;
      Pool       : Byte_Array;
      Base       : Length;
      Section    : U32;
      M          : Map_Context;
      Entries    : Entry_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Counts     : in out Tables;
      Steps      : in out Step_Count;
      Store      : in out Byte_Array;
      Where      : in out Region_Map;
      Row        : out Big;
      Stop_At    : out Big;
      Result     : out Outcome)
   is
      C           : constant Context :=
        (Base      => Base,
         Saved     => Version_Of (M.Version),
         Pooled    => (First => Big (M.Pool.Types_First), Count => Big (M.Pool.Types_Count)),
         Top_Known => M.Pool.Grammar = Code (Pool_Grammar),
         Top_First => Big (M.Pool.Top_First),
         Top_Count => Big (M.Pool.Top_Count),
         Flattened => False);
      W           : Walk := (Steps => Steps, F => (Failed => False, At_Pos => 0), Counts => Counts, State => Ok);
      Indexed     : constant Boolean := M.Map.Form = Code (Lw.Maps.Indexed);
      Slots_First : constant Big := Count (Where, T_Data_Slot);
      At_Pos      : Big := 0;
      Last_End    : Big := 0;
      Next        : Big;
      Has_Slot    : Boolean;
      Fault       : Big := -1;
      E_Row       : Big;
      Image       : Row_Image;
      Added       : Boolean;
      Slots       : Big;
   begin
      Row := 0;
      Stop_At := -1;
      Result := Undecoded;
      for I in 0 .. Big (M.Map.Entries_Count) - 1 loop
         pragma Loop_Invariant (Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
                                and then Ready (W) and then At_Pos in 0 .. Data'Length
                                and then Last_End in 0 .. At_Pos and then Fault = -1
                                and then Count (Where, T_Data_Slot) >= Slots_First);
         E_Row := Big (M.Map.Entries_First) + I;
         if E_Row >= Entries'Length then
            Fault := At_Pos;
            exit;
         end if;
         Entry_Step (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, Entries (E_Row),
                     Indexed, At_Pos, Next, Has_Slot);
         if W.State /= Ok then
            Counts := W.Counts;
            Steps := W.Steps;
            Result := No_Room;
            return;
         end if;
         if W.F.Failed then
            Fault := W.F.At_Pos;
            exit;
         end if;
         if Next < At_Pos then
            Fault := At_Pos;
            exit;
         end if;
         if Has_Slot then
            Image := Blank;
            Set_Field_Value (Image, Places (T_Data_Slot), Data_Slot_Slot (F_Entry), U32 (E_Row));
            Set_Field_Span (Image, Places (T_Data_Slot), Data_Slot_Slot (F_Before),
                            (First => U32 (Base + Last_End), Len => U32 (At_Pos - Last_End)));
            Set_Field_Span (Image, Places (T_Data_Slot), Data_Slot_Slot (F_Value),
                            (First => U32 (Base + At_Pos), Len => U32 (Next - At_Pos)));
            Append (Store, Where, T_Data_Slot, Image, Added);
            if not Added then
               Counts := W.Counts;
               Steps := W.Steps;
               Result := No_Room;
               return;
            end if;
            Last_End := Next;
         end if;
         At_Pos := Next;
      end loop;
      Counts := W.Counts;
      Steps := W.Steps;
      if Fault < 0 and then At_Pos /= Data'Length then
         Fault := At_Pos;
      end if;
      Slots := Count (Where, T_Data_Slot) - Slots_First;
      if Fault >= 0 and then Slots = 0 then
         return;
      end if;
      Image := Blank;
      Set_Field_Value (Image, Places (T_Data_Space), Data_Space_Slot (F_Section), Section);
      Set_Field_Span (Image, Places (T_Data_Space), Data_Space_Slot (F_Slots),
                      (First => U32 (Slots_First), Len => U32 (Slots)));
      Set_Field_Span (Image, Places (T_Data_Space), Data_Space_Slot (F_Rest),
                      (First => U32 (Base + Last_End), Len => U32 (Data'Length - Last_End)));
      Row := Count (Where, T_Data_Space);
      Append (Store, Where, T_Data_Space, Image, Added);
      Result := (if Added then Decoded else No_Room);
      Stop_At := Fault;
   end Decode;

   procedure Encode
     (Row    : Big;
      Pool   : Byte_Array;
      Store  : Byte_Array;
      Where  : Region_Map;
      Base   : Big;
      Target : in out Byte_Array;
      Marks  : in out Extent_Array;
      S      : in out Sink)
   is
      Writing_0   : constant Boolean := S.Writing;
      Recording_0 : constant Boolean := S.Recording;
      Image       : Row_Image;
      Slot_Image  : Row_Image;
      Slots       : Span;
      Start       : Big;
   begin
      if Row not in 0 .. Count (Where, T_Data_Space) - 1 then
         S.Ok := False;
         return;
      end if;
      Image := Load (Store, Where, T_Data_Space, Row);
      Slots := Field_Span (Image, Places (T_Data_Space), Data_Space_Slot (F_Slots));
      if Big (Slots.First) + Big (Slots.Len) > Count (Where, T_Data_Slot) then
         S.Ok := False;
         return;
      end if;
      for K in Big (Slots.First) .. Big (Slots.First) + Big (Slots.Len) - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = Writing_0 and then S.Recording = Recording_0);
         exit when not S.Ok;
         Slot_Image := Load (Store, Where, T_Data_Slot, K);
         Start := S.Pos;
         Put_Span (Target, S, Pool, Field_Span (Slot_Image, Places (T_Data_Slot), Data_Slot_Slot (F_Before)));
         Put_Span (Target, S, Pool, Field_Span (Slot_Image, Places (T_Data_Slot), Data_Slot_Slot (F_Value)));
         Mark (Marks, S, Base, T_Data_Slot, K, Start, S.Pos - Start);
      end loop;
      Put_Span (Target, S, Pool, Field_Span (Image, Places (T_Data_Space), Data_Space_Slot (F_Rest)));
   end Encode;

end Lw.Data_Space;
