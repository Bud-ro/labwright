with Lw.Node_Query;  use Lw.Node_Query;
with Lw.Wire_Work;   use Lw.Wire_Work;
with Lw.Wire_Types;  use Lw.Wire_Types;

package body Lw.Wire_Links is

   function In_Ends (Ends : Wire_End_Row_Array; W : Wire_Row) return Boolean is
     (Big (W.Ends_First) + Big (W.Ends_Count) <= Ends'Length)
   with Pre => Ends'First = 0;

   procedure Link
     (Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Types      : Type_Array;
      Pools      : Pool_Array;
      Words      : Word_Array;
      Texts      : Text_Array;
      Slots      : Slot_Array;
      Wires      : in out Wire_Row_Array;
      Ends       : in out Wire_End_Row_Array)
   is
      Sources : Natural range 0 .. 2;
      Source  : U32;
      First   : Big;
      Stop    : Big;
      R       : Reading;
   begin
      for K in Ends'Range loop
         if Ends (K).Object /= None and then Big (Ends (K).Object) < Slots'Length then
            Ends (K).Terminal := Slots (Big (Ends (K).Object)).Terminal_Of;
         end if;
      end loop;
      for W in Wires'Range loop
         if In_Ends (Ends, Wires (W)) then
            First := Big (Wires (W).Ends_First);
            Stop := First + Big (Wires (W).Ends_Count);
            Sources := 0;
            Source := None;
            for K in First .. Stop - 1 loop
               if Ends (K).Object /= None and then Big (Ends (K).Object) < Objects'Length
                 and then not Is_Sink (Objects, Facts, Ref_Rows, References, Key, Order, Big (Ends (K).Object))
               then
                  if Sources < 2 then
                     Sources := Sources + 1;
                  end if;
                  Source := U32 (K);
               end if;
            end loop;
            if Sources = 1 then
               Wires (W).Source := Source;
            end if;
         end if;
      end loop;
      for W in Wires'Range loop
         if In_Ends (Ends, Wires (W)) then
            First := Big (Wires (W).Ends_First);
            Stop := First + Big (Wires (W).Ends_Count);
            R := Wire_Type (Pool, Types, Pools, Words, Texts, Objects, Wires (W), Ends (First .. Stop - 1));
            Wires (W).Type_Of := R.Type_Of;
            if R.Disagree then
               Wires (W).Known := Wires (W).Known or Bit (Ends_Disagree);
            end if;
            for K in First .. Stop - 1 loop
               Ends (K).Type_Of := End_Type (Pool, Types, Pools, Words, Texts, Objects, Wires (W), Ends (K));
            end loop;
         end if;
         if Big (Wires (W).Object) < Objects'Length then
            Wires (W).Inside := Inside_Of (Objects, Slots, Big (Wires (W).Object));
         end if;
      end loop;
   end Link;

end Lw.Wire_Links;
